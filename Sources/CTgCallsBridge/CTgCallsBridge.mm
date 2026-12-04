#import "CTgCallsBridge.h"

#import <AudioToolbox/AudioToolbox.h>
#import <CoreAudio/CoreAudio.h>
#import <CoreVideo/CoreVideo.h>
#import <Foundation/Foundation.h>

#include <tgcalls/Instance.h>
#include <tgcalls/InstanceImpl.h>
#include <tgcalls/StaticThreads.h>
#include <tgcalls/VideoCaptureInterface.h>
#include <tgcalls/group/GroupInstanceCustomImpl.h>
#include <tgcalls/v2/InstanceV2Impl.h>
#include <tgcalls/v2/InstanceV2ReferenceImpl.h>

#import "sdk/objc/components/audio/RTCAudioDevice.h"
#import "sdk/objc/components/video_frame_buffer/RTCCVPixelBuffer.h"
#import "sdk/objc/native/api/objc_audio_device_module.h"
#include "sdk/objc/native/src/objc_frame_buffer.h"

#include "api/video/i420_buffer.h"
#include "api/video/video_frame.h"
#include "api/video/video_sink_interface.h"
#include "third_party/libyuv/include/libyuv.h"

#include <algorithm>
#include <array>
#include <atomic>
#include <cstring>
#include <map>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

namespace {

std::once_flag gRegisterFlag;
std::vector<std::string> gOrderedVersions;

void EnsureRegistered() {
    std::call_once(gRegisterFlag, [] {
        tgcalls::Register<tgcalls::InstanceImpl>();
        tgcalls::Register<tgcalls::InstanceV2Impl>();
        tgcalls::Register<tgcalls::InstanceV2ReferenceImpl>();

        auto raw = tgcalls::Meta::Versions();
        std::reverse(raw.begin(), raw.end());
        gOrderedVersions = std::move(raw);
    });
}

AudioDeviceID LookupCoreAudioDeviceByUID(NSString *uid, bool wantInput) {
    if (uid.length > 0) {
        AudioObjectPropertyAddress addr = {
            kAudioHardwarePropertyDevices,
            kAudioObjectPropertyScopeGlobal,
            kAudioObjectPropertyElementMain
        };
        UInt32 dataSize = 0;
        if (AudioObjectGetPropertyDataSize(kAudioObjectSystemObject, &addr, 0, nullptr, &dataSize) == noErr && dataSize > 0) {
            UInt32 count = dataSize / sizeof(AudioDeviceID);
            std::vector<AudioDeviceID> ids(count);
            if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &addr, 0, nullptr, &dataSize, ids.data()) == noErr) {
                for (AudioDeviceID devId : ids) {
                    CFStringRef cfUid = nullptr;
                    UInt32 uidSize = sizeof(cfUid);
                    AudioObjectPropertyAddress uidAddr = {
                        kAudioDevicePropertyDeviceUID,
                        kAudioObjectPropertyScopeGlobal,
                        kAudioObjectPropertyElementMain
                    };
                    if (AudioObjectGetPropertyData(devId, &uidAddr, 0, nullptr, &uidSize, &cfUid) == noErr && cfUid) {
                        bool match = [(__bridge NSString *)cfUid isEqualToString:uid];
                        CFRelease(cfUid);
                        if (match) {
                            return devId;
                        }
                    }
                }
            }
        }
    }

    AudioObjectPropertyAddress defAddr = {
        wantInput ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice,
        kAudioObjectPropertyScopeGlobal,
        kAudioObjectPropertyElementMain
    };
    AudioDeviceID defaultId = kAudioObjectUnknown;
    UInt32 size = sizeof(defaultId);
    if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &defAddr, 0, nullptr, &size, &defaultId) == noErr) {
        return defaultId;
    }
    return kAudioObjectUnknown;
}

bool DeviceHasChannels(AudioDeviceID devId, bool inputScope) {
    if (devId == kAudioObjectUnknown) {
        return false;
    }
    AudioObjectPropertyAddress streamAddr = {
        kAudioDevicePropertyStreamConfiguration,
        inputScope ? kAudioObjectPropertyScopeInput : kAudioObjectPropertyScopeOutput,
        kAudioObjectPropertyElementMain
    };
    UInt32 size = 0;
    if (AudioObjectGetPropertyDataSize(devId, &streamAddr, 0, nullptr, &size) != noErr || size == 0) {
        return false;
    }
    std::vector<uint8_t> storage(size);
    auto *abl = reinterpret_cast<AudioBufferList *>(storage.data());
    if (AudioObjectGetPropertyData(devId, &streamAddr, 0, nullptr, &size, abl) != noErr) {
        return false;
    }
    UInt32 totalChannels = 0;
    for (UInt32 i = 0; i < abl->mNumberBuffers; ++i) {
        totalChannels += abl->mBuffers[i].mNumberChannels;
    }
    return totalChannels > 0;
}

AudioStreamBasicDescription MakeMonoPCM16Format(Float64 sampleRate) {
    AudioStreamBasicDescription fmt = {};
    fmt.mSampleRate = sampleRate;
    fmt.mFormatID = kAudioFormatLinearPCM;
    fmt.mFormatFlags = kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked | kAudioFormatFlagsNativeEndian;
    fmt.mBytesPerPacket = 2;
    fmt.mFramesPerPacket = 1;
    fmt.mBytesPerFrame = 2;
    fmt.mChannelsPerFrame = 1;
    fmt.mBitsPerChannel = 16;
    return fmt;
}

} // namespace

// MARK: - Audio diagnostics

static std::mutex gAudioDiagMutex;
static std::string gAudioDiag;

static void GGDiag(NSString *line) {
    NSLog(@"[Gramgram audio] %@", line);
    std::lock_guard<std::mutex> lock(gAudioDiagMutex);
    gAudioDiag += std::string(line.UTF8String ?: "") + "\n";
}

// MARK: - macOS CoreAudio RTCAudioDevice (VoiceProcessingIO + Dual-HAL Fallback)

@interface GGMacAudioDevice : NSObject <RTC_OBJC_TYPE(RTCAudioDevice)>
- (instancetype)initWithInputUID:(nullable NSString *)inputUID outputUID:(nullable NSString *)outputUID;
- (void)updateInputUID:(nullable NSString *)inputUID outputUID:(nullable NSString *)outputUID;
- (void)setSpeakerMuted:(BOOL)muted;
@end

@implementation GGMacAudioDevice {
    __weak id<RTC_OBJC_TYPE(RTCAudioDeviceDelegate)> _delegate;
    std::mutex _unitMutex;
    AudioUnit _vpioUnit;
    AudioUnit _halPlayoutUnit;
    AudioUnit _halRecordUnit;
    NSString *_inputUID;
    NSString *_outputUID;
    std::atomic<bool> _isInitialized;
    std::atomic<bool> _isPlayoutInitialized;
    std::atomic<bool> _isRecordingInitialized;
    std::atomic<bool> _isPlaying;
    std::atomic<bool> _isRecording;
    std::atomic<bool> _speakerMuted;
    BOOL _vpioDisabled;
}

static constexpr Float64 kGGSampleRate = 48000.0;
static constexpr AudioUnitElement kGGOutputBus = 0;
static constexpr AudioUnitElement kGGInputBus = 1;

- (instancetype)initWithInputUID:(nullable NSString *)inputUID outputUID:(nullable NSString *)outputUID {
    self = [super init];
    if (self) {
        _inputUID = [inputUID copy];
        _outputUID = [outputUID copy];
        _vpioUnit = nullptr;
        _halPlayoutUnit = nullptr;
        _halRecordUnit = nullptr;
        _isInitialized.store(false);
        _isPlayoutInitialized.store(false);
        _isRecordingInitialized.store(false);
        _isPlaying.store(false);
        _isRecording.store(false);
        _speakerMuted.store(false);
    }
    return self;
}

- (void)dealloc {
    [self disposeUnitsLocked];
}

- (double)deviceInputSampleRate { return kGGSampleRate; }
- (NSTimeInterval)inputIOBufferDuration { return 0.01; }
- (NSInteger)inputNumberOfChannels { return 1; }
- (NSTimeInterval)inputLatency { return 0.012; }

- (double)deviceOutputSampleRate { return kGGSampleRate; }
- (NSTimeInterval)outputIOBufferDuration { return 0.01; }
- (NSInteger)outputNumberOfChannels { return 1; }
- (NSTimeInterval)outputLatency { return 0.012; }

- (BOOL)isInitialized { return _isInitialized.load(); }
- (BOOL)isPlayoutInitialized { return _isPlayoutInitialized.load(); }
- (BOOL)isPlaying { return _isPlaying.load(); }
- (BOOL)isRecordingInitialized { return _isRecordingInitialized.load(); }
- (BOOL)isRecording { return _isRecording.load(); }

- (void)setSpeakerMuted:(BOOL)muted {
    _speakerMuted.store(muted);
}

static OSStatus GGPlayoutRenderProc(
    void *inRefCon,
    AudioUnitRenderActionFlags *ioActionFlags,
    const AudioTimeStamp *inTimeStamp,
    UInt32 inBusNumber,
    UInt32 inNumberFrames,
    AudioBufferList *ioData
) {
    GGMacAudioDevice *self = (__bridge GGMacAudioDevice *)inRefCon;
    if (!ioData || ioData->mNumberBuffers == 0) {
        return noErr;
    }
    id<RTC_OBJC_TYPE(RTCAudioDeviceDelegate)> delegate = self->_delegate;
    if (!self->_isPlaying.load(std::memory_order_relaxed) ||
        self->_speakerMuted.load(std::memory_order_relaxed) ||
        delegate == nil) {
        *ioActionFlags |= kAudioUnitRenderAction_OutputIsSilence;
        for (UInt32 i = 0; i < ioData->mNumberBuffers; ++i) {
            if (ioData->mBuffers[i].mData) {
                memset(ioData->mBuffers[i].mData, 0, ioData->mBuffers[i].mDataByteSize);
            }
        }
        return noErr;
    }
    OSStatus status = delegate.getPlayoutData(ioActionFlags, inTimeStamp, inBusNumber, inNumberFrames, ioData);
    if (self->_speakerMuted.load(std::memory_order_relaxed)) {
        *ioActionFlags |= kAudioUnitRenderAction_OutputIsSilence;
        for (UInt32 i = 0; i < ioData->mNumberBuffers; ++i) {
            if (ioData->mBuffers[i].mData) {
                memset(ioData->mBuffers[i].mData, 0, ioData->mBuffers[i].mDataByteSize);
            }
        }
    }
    return status;
}

static OSStatus GGRecordInputProc(
    void *inRefCon,
    AudioUnitRenderActionFlags *ioActionFlags,
    const AudioTimeStamp *inTimeStamp,
    UInt32 inBusNumber,
    UInt32 inNumberFrames,
    AudioBufferList *ioData
) {
    GGMacAudioDevice *self = (__bridge GGMacAudioDevice *)inRefCon;
    if (!self->_isRecording.load(std::memory_order_relaxed)) {
        return noErr;
    }
    id<RTC_OBJC_TYPE(RTCAudioDeviceDelegate)> delegate = self->_delegate;
    if (delegate == nil) {
        return noErr;
    }
    AudioUnit sourceUnit = self->_vpioUnit ? self->_vpioUnit : self->_halRecordUnit;
    if (!sourceUnit) {
        return noErr;
    }
    return delegate.deliverRecordedData(
        ioActionFlags,
        inTimeStamp,
        inBusNumber,
        inNumberFrames,
        nullptr,
        sourceUnit,
        ^OSStatus(
            AudioUnitRenderActionFlags *flags,
            const AudioTimeStamp *ts,
            NSInteger bus,
            UInt32 frames,
            AudioBufferList *bufferList,
            void *renderCtx
        ) {
            return AudioUnitRender(static_cast<AudioUnit>(renderCtx), flags, ts, static_cast<UInt32>(bus), frames, bufferList);
        }
    );
}

- (BOOL)trySetupVoiceProcessingUnitLockedWithInputDevice:(AudioDeviceID)inDev outputDevice:(AudioDeviceID)outDev {
    if (_vpioDisabled) {
        return NO;
    }
    // Only use unified VoiceProcessingIO when using system defaults or when a valid mic exists.
    if (!DeviceHasChannels(inDev, true) || !DeviceHasChannels(outDev, false)) {
        GGDiag([NSString stringWithFormat:@"VPIO skipped: in=%u out=%u have no channels", (unsigned)inDev, (unsigned)outDev]);
        return NO;
    }
    if (_inputUID.length > 0 || _outputUID.length > 0) {
        // Explicit separate device routing is more reliable with dedicated HAL units on macOS.
        return NO;
    }

    AudioComponentDescription desc = {};
    desc.componentType = kAudioUnitType_Output;
    desc.componentSubType = kAudioUnitSubType_VoiceProcessingIO;
    desc.componentManufacturer = kAudioUnitManufacturer_Apple;

    AudioComponent comp = AudioComponentFindNext(nullptr, &desc);
    if (!comp) {
        return NO;
    }
    AudioUnit unit = nullptr;
    if (AudioComponentInstanceNew(comp, &unit) != noErr || !unit) {
        return NO;
    }

    UInt32 one = 1;
    UInt32 zero = 0;
    if (AudioUnitSetProperty(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, kGGInputBus, &one, sizeof(one)) != noErr ||
        AudioUnitSetProperty(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output, kGGOutputBus, &one, sizeof(one)) != noErr) {
        GGDiag([NSString stringWithFormat:@"VPIO setup failed at line %d", __LINE__]);
        AudioComponentInstanceDispose(unit);
        return NO;
    }

    AudioStreamBasicDescription fmt = MakeMonoPCM16Format(kGGSampleRate);
    if (AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, kGGInputBus, &fmt, sizeof(fmt)) != noErr ||
        AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, kGGOutputBus, &fmt, sizeof(fmt)) != noErr) {
        GGDiag([NSString stringWithFormat:@"VPIO setup failed at line %d", __LINE__]);
        AudioComponentInstanceDispose(unit);
        return NO;
    }

    AudioUnitSetProperty(unit, kAudioUnitProperty_ShouldAllocateBuffer, kAudioUnitScope_Output, kGGInputBus, &zero, sizeof(zero));

    AURenderCallbackStruct renderCb = { GGPlayoutRenderProc, (__bridge void *)self };
    AURenderCallbackStruct inputCb = { GGRecordInputProc, (__bridge void *)self };
    if (AudioUnitSetProperty(unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, kGGOutputBus, &renderCb, sizeof(renderCb)) != noErr ||
        AudioUnitSetProperty(unit, kAudioOutputUnitProperty_SetInputCallback, kAudioUnitScope_Global, kGGInputBus, &inputCb, sizeof(inputCb)) != noErr) {
        GGDiag([NSString stringWithFormat:@"VPIO setup failed at line %d", __LINE__]);
        AudioComponentInstanceDispose(unit);
        return NO;
    }

    UInt32 enableAgc = 1;
    AudioUnitSetProperty(unit, kAUVoiceIOProperty_VoiceProcessingEnableAGC, kAudioUnitScope_Global, kGGInputBus, &enableAgc, sizeof(enableAgc));

    if (AudioUnitInitialize(unit) != noErr) {
        GGDiag([NSString stringWithFormat:@"VPIO setup failed at line %d", __LINE__]);
        AudioComponentInstanceDispose(unit);
        return NO;
    }

    GGDiag(@"VPIO unit ready");
    _vpioUnit = unit;
    return YES;
}

- (BOOL)setupHALUnitsLockedWithInputDevice:(AudioDeviceID)inDev outputDevice:(AudioDeviceID)outDev {
    AudioStreamBasicDescription fmt = MakeMonoPCM16Format(kGGSampleRate);

    if (DeviceHasChannels(outDev, false)) {
        AudioComponentDescription outDesc = {};
        outDesc.componentType = kAudioUnitType_Output;
        outDesc.componentSubType = kAudioUnitSubType_HALOutput;
        outDesc.componentManufacturer = kAudioUnitManufacturer_Apple;
        if (AudioComponent outComp = AudioComponentFindNext(nullptr, &outDesc)) {
            AudioUnit outUnit = nullptr;
            if (AudioComponentInstanceNew(outComp, &outUnit) == noErr && outUnit) {
                UInt32 one = 1;
                UInt32 zero = 0;
                AudioUnitSetProperty(outUnit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output, kGGOutputBus, &one, sizeof(one));
                AudioUnitSetProperty(outUnit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, kGGInputBus, &zero, sizeof(zero));
                AudioUnitSetProperty(outUnit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, kGGOutputBus, &outDev, sizeof(outDev));
                AudioUnitSetProperty(outUnit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, kGGOutputBus, &fmt, sizeof(fmt));
                AURenderCallbackStruct renderCb = { GGPlayoutRenderProc, (__bridge void *)self };
                AudioUnitSetProperty(outUnit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, kGGOutputBus, &renderCb, sizeof(renderCb));
                OSStatus outInit = AudioUnitInitialize(outUnit);
                GGDiag([NSString stringWithFormat:@"HAL playout init status %d (device %u)", (int)outInit, (unsigned)outDev]);
                if (outInit == noErr) {
                    _halPlayoutUnit = outUnit;
                } else {
                    AudioComponentInstanceDispose(outUnit);
                }
            }
        }
    }

    if (DeviceHasChannels(inDev, true)) {
        AudioComponentDescription inDesc = {};
        inDesc.componentType = kAudioUnitType_Output;
        inDesc.componentSubType = kAudioUnitSubType_HALOutput;
        inDesc.componentManufacturer = kAudioUnitManufacturer_Apple;
        if (AudioComponent inComp = AudioComponentFindNext(nullptr, &inDesc)) {
            AudioUnit inUnit = nullptr;
            if (AudioComponentInstanceNew(inComp, &inUnit) == noErr && inUnit) {
                UInt32 one = 1;
                UInt32 zero = 0;
                AudioUnitSetProperty(inUnit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, kGGInputBus, &one, sizeof(one));
                AudioUnitSetProperty(inUnit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output, kGGOutputBus, &zero, sizeof(zero));
                AudioUnitSetProperty(inUnit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, kGGOutputBus, &inDev, sizeof(inDev));
                AudioUnitSetProperty(inUnit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, kGGInputBus, &fmt, sizeof(fmt));
                AudioUnitSetProperty(inUnit, kAudioUnitProperty_ShouldAllocateBuffer, kAudioUnitScope_Output, kGGInputBus, &zero, sizeof(zero));
                AURenderCallbackStruct inputCb = { GGRecordInputProc, (__bridge void *)self };
                AudioUnitSetProperty(inUnit, kAudioOutputUnitProperty_SetInputCallback, kAudioUnitScope_Global, kGGInputBus, &inputCb, sizeof(inputCb));
                OSStatus inInit = AudioUnitInitialize(inUnit);
                GGDiag([NSString stringWithFormat:@"HAL record init status %d (device %u)", (int)inInit, (unsigned)inDev]);
                if (inInit == noErr) {
                    _halRecordUnit = inUnit;
                } else {
                    AudioComponentInstanceDispose(inUnit);
                }
            }
        }
    }

    return (_halPlayoutUnit != nullptr || _halRecordUnit != nullptr);
}

- (void)ensureUnitsCreatedLocked {
    if (_vpioUnit || _halPlayoutUnit || _halRecordUnit) {
        return;
    }
    AudioDeviceID inDev = LookupCoreAudioDeviceByUID(_inputUID, true);
    AudioDeviceID outDev = LookupCoreAudioDeviceByUID(_outputUID, false);
    if (![self trySetupVoiceProcessingUnitLockedWithInputDevice:inDev outputDevice:outDev]) {
        [self setupHALUnitsLockedWithInputDevice:inDev outputDevice:outDev];
    }
}

- (void)syncRunningStateLocked {
    bool wantAny = _isPlaying.load() || _isRecording.load();
    if (_vpioUnit) {
        if (wantAny) {
            OSStatus st = AudioOutputUnitStart(_vpioUnit);
            GGDiag([NSString stringWithFormat:@"VPIO start status %d (playing=%d recording=%d)", (int)st, (int)_isPlaying.load(), (int)_isRecording.load()]);
            if (st != noErr) {
                // The combined voice-processing unit refused to run (for example without microphone access):
                // drop it and use separate output and input units so playback still works.
                _vpioDisabled = YES;
                AudioOutputUnitStop(_vpioUnit);
                AudioUnitUninitialize(_vpioUnit);
                AudioComponentInstanceDispose(_vpioUnit);
                _vpioUnit = nullptr;
                [self ensureUnitsCreatedLocked];
                [self syncRunningStateLocked];
            }
        } else {
            AudioOutputUnitStop(_vpioUnit);
        }
        return;
    }
    if (_halPlayoutUnit) {
        if (_isPlaying.load()) {
            OSStatus st = AudioOutputUnitStart(_halPlayoutUnit);
            GGDiag([NSString stringWithFormat:@"HAL playout start status %d", (int)st]);
        } else {
            AudioOutputUnitStop(_halPlayoutUnit);
        }
    }
    if (_halRecordUnit) {
        if (_isRecording.load()) {
            OSStatus st = AudioOutputUnitStart(_halRecordUnit);
            GGDiag([NSString stringWithFormat:@"HAL record start status %d", (int)st]);
        } else {
            AudioOutputUnitStop(_halRecordUnit);
        }
    }
}

- (void)disposeUnitsLocked {
    auto disposeOne = [](AudioUnit &u) {
        if (u) {
            AudioOutputUnitStop(u);
            AudioUnitUninitialize(u);
            AudioComponentInstanceDispose(u);
            u = nullptr;
        }
    };
    disposeOne(_vpioUnit);
    disposeOne(_halPlayoutUnit);
    disposeOne(_halRecordUnit);
}

- (void)updateInputUID:(nullable NSString *)inputUID outputUID:(nullable NSString *)outputUID {
    id<RTC_OBJC_TYPE(RTCAudioDeviceDelegate)> delegate = _delegate;
    auto rebuildBlock = ^{
        std::lock_guard<std::mutex> lock(self->_unitMutex);
        NSString *newIn = [inputUID copy];
        NSString *newOut = [outputUID copy];
        bool sameIn = (newIn == self->_inputUID) || (newIn && [newIn isEqualToString:self->_inputUID]);
        bool sameOut = (newOut == self->_outputUID) || (newOut && [newOut isEqualToString:self->_outputUID]);
        if (sameIn && sameOut) {
            return;
        }
        self->_inputUID = newIn;
        self->_outputUID = newOut;
        bool wasActive = self->_isPlaying.load() || self->_isRecording.load();
        [self disposeUnitsLocked];
        if (delegate) {
            [delegate notifyAudioInputInterrupted];
            [delegate notifyAudioOutputInterrupted];
        }
        if (wasActive) {
            [self ensureUnitsCreatedLocked];
            [self syncRunningStateLocked];
        }
    };
    if (delegate) {
        [delegate dispatchAsync:rebuildBlock];
    } else {
        rebuildBlock();
    }
}

- (BOOL)initializeWithDelegate:(id<RTC_OBJC_TYPE(RTCAudioDeviceDelegate)>)delegate {
    std::lock_guard<std::mutex> lock(_unitMutex);
    _delegate = delegate;
    _isInitialized.store(true);
    return YES;
}

- (BOOL)terminateDevice {
    std::lock_guard<std::mutex> lock(_unitMutex);
    _isPlaying.store(false);
    _isRecording.store(false);
    [self disposeUnitsLocked];
    _isPlayoutInitialized.store(false);
    _isRecordingInitialized.store(false);
    _isInitialized.store(false);
    _delegate = nil;
    return YES;
}

- (BOOL)initializePlayout {
    std::lock_guard<std::mutex> lock(_unitMutex);
    [self ensureUnitsCreatedLocked];
    _isPlayoutInitialized.store(true);
    return YES;
}

- (BOOL)startPlayout {
    std::lock_guard<std::mutex> lock(_unitMutex);
    [self ensureUnitsCreatedLocked];
    _isPlaying.store(true);
    [self syncRunningStateLocked];
    return YES;
}

- (BOOL)stopPlayout {
    std::lock_guard<std::mutex> lock(_unitMutex);
    _isPlaying.store(false);
    [self syncRunningStateLocked];
    _isPlayoutInitialized.store(false);
    return YES;
}

- (BOOL)initializeRecording {
    std::lock_guard<std::mutex> lock(_unitMutex);
    [self ensureUnitsCreatedLocked];
    _isRecordingInitialized.store(true);
    return YES;
}

- (BOOL)startRecording {
    std::lock_guard<std::mutex> lock(_unitMutex);
    [self ensureUnitsCreatedLocked];
    _isRecording.store(true);
    [self syncRunningStateLocked];
    return YES;
}

- (BOOL)stopRecording {
    std::lock_guard<std::mutex> lock(_unitMutex);
    _isRecording.store(false);
    [self syncRunningStateLocked];
    _isRecordingInitialized.store(false);
    return YES;
}

@end

// MARK: - Zero-Copy / Pool-Backed Video Sink

namespace {

class GGVideoSink final : public rtc::VideoSinkInterface<webrtc::VideoFrame> {
public:
    using FrameCallback = std::function<void(CVPixelBufferRef, int32_t)>;

    GGVideoSink(std::shared_ptr<std::atomic<bool>> alive, FrameCallback callback)
        : _alive(std::move(alive)), _callback(std::move(callback)) {}

    ~GGVideoSink() override {
        std::lock_guard<std::mutex> lock(_poolMutex);
        if (_pixelBufferPool) {
            CVPixelBufferPoolRelease(_pixelBufferPool);
            _pixelBufferPool = nullptr;
        }
    }

    void OnFrame(const webrtc::VideoFrame &frame) override {
        if (!_alive->load(std::memory_order_acquire) || !_callback) {
            return;
        }
        const int32_t rotation = static_cast<int32_t>(frame.rotation());
        auto buffer = frame.video_frame_buffer();
        if (!buffer) {
            return;
        }

        // 1. Hardware VideoToolbox / AVFoundation zero-copy path
        if (buffer->type() == webrtc::VideoFrameBuffer::Type::kNative) {
            id<RTC_OBJC_TYPE(RTCVideoFrameBuffer)> objcBuf = webrtc::ToObjCVideoFrameBuffer(buffer);
            if ([objcBuf isKindOfClass:[RTC_OBJC_TYPE(RTCCVPixelBuffer) class]]) {
                auto *cvBuf = static_cast<RTC_OBJC_TYPE(RTCCVPixelBuffer) *>(objcBuf);
                CVPixelBufferRef pb = cvBuf.pixelBuffer;
                if (pb && _alive->load(std::memory_order_acquire)) {
                    _callback(pb, rotation);
                    return;
                }
            }
        }

        // 2. Software VP8 / VP9 / H264 I420 -> IOSurface BGRA CVPixelBufferPool path
        rtc::scoped_refptr<webrtc::I420BufferInterface> i420 = buffer->ToI420();
        if (!i420) {
            return;
        }
        const int w = i420->width();
        const int h = i420->height();
        if (w <= 0 || h <= 0) {
            return;
        }

        CVPixelBufferRef outPB = createPooledBGRA(w, h);
        if (!outPB) {
            return;
        }
        if (CVPixelBufferLockBaseAddress(outPB, 0) == kCVReturnSuccess) {
            auto *dst = static_cast<uint8_t *>(CVPixelBufferGetBaseAddress(outPB));
            const int dstStride = static_cast<int>(CVPixelBufferGetBytesPerRow(outPB));
            libyuv::I420ToARGB(
                i420->DataY(), i420->StrideY(),
                i420->DataU(), i420->StrideU(),
                i420->DataV(), i420->StrideV(),
                dst, dstStride,
                w, h
            );
            CVPixelBufferUnlockBaseAddress(outPB, 0);
            if (_alive->load(std::memory_order_acquire)) {
                _callback(outPB, rotation);
            }
        }
        CVPixelBufferRelease(outPB);
    }

private:
    CVPixelBufferRef createPooledBGRA(int width, int height) {
        std::lock_guard<std::mutex> lock(_poolMutex);
        if (!_pixelBufferPool || _poolWidth != width || _poolHeight != height) {
            if (_pixelBufferPool) {
                CVPixelBufferPoolRelease(_pixelBufferPool);
                _pixelBufferPool = nullptr;
            }
            NSDictionary *attrs = @{
                (__bridge NSString *)kCVPixelBufferPixelFormatTypeKey : @(kCVPixelFormatType_32BGRA),
                (__bridge NSString *)kCVPixelBufferWidthKey : @(width),
                (__bridge NSString *)kCVPixelBufferHeightKey : @(height),
                (__bridge NSString *)kCVPixelBufferIOSurfacePropertiesKey : @{}
            };
            CVPixelBufferPoolCreate(kCFAllocatorDefault, nullptr, (__bridge CFDictionaryRef)attrs, &_pixelBufferPool);
            _poolWidth = width;
            _poolHeight = height;
        }
        if (!_pixelBufferPool) {
            return nullptr;
        }
        CVPixelBufferRef pb = nullptr;
        CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, _pixelBufferPool, &pb);
        return pb;
    }

    std::shared_ptr<std::atomic<bool>> _alive;
    FrameCallback _callback;
    std::mutex _poolMutex;
    CVPixelBufferPoolRef _pixelBufferPool = nullptr;
    int _poolWidth = 0;
    int _poolHeight = 0;
};

} // namespace

// MARK: - Opaque Handle Structs

struct GGCallOpaque {
    std::shared_ptr<std::atomic<bool>> alive = std::make_shared<std::atomic<bool>>(true);
    GGCallCallbacks callbacks = {};
    GGMacAudioDevice *audioDevice = nil;
    std::shared_ptr<tgcalls::VideoCaptureInterface> videoCapture;
    std::shared_ptr<GGVideoSink> remoteVideoSink;
    std::shared_ptr<GGVideoSink> localVideoSink;
    std::unique_ptr<tgcalls::Instance> instance;
};

struct GGGroupCallOpaque {
    std::shared_ptr<std::atomic<bool>> alive = std::make_shared<std::atomic<bool>>(true);
    GGGroupCallCallbacks callbacks = {};
    GGMacAudioDevice *audioDevice = nil;
    std::shared_ptr<tgcalls::VideoCaptureInterface> videoCapture;
    std::shared_ptr<GGVideoSink> localVideoSink;
    std::map<std::string, std::shared_ptr<GGVideoSink>> remoteSinksByEndpoint;
    std::unique_ptr<tgcalls::GroupInstanceCustomImpl> instance;
};

// MARK: - Exported C Functions

extern "C" {

int32_t gg_tgcalls_max_layer(void) {
    EnsureRegistered();
    return tgcalls::Meta::MaxLayer();
}

int32_t gg_tgcalls_version_count(void) {
    EnsureRegistered();
    return static_cast<int32_t>(gOrderedVersions.size());
}

const char * _Nullable gg_tgcalls_version_at(int32_t index) {
    EnsureRegistered();
    if (index < 0 || index >= static_cast<int32_t>(gOrderedVersions.size())) {
        return nullptr;
    }
    return gOrderedVersions[static_cast<size_t>(index)].c_str();
}

int32_t gg_tgcalls_list_audio_devices(GGAudioDeviceInfo * _Nonnull outDevices, int32_t maxCount) {
    if (!outDevices || maxCount <= 0) {
        return 0;
    }
    AudioObjectPropertyAddress addr = {
        kAudioHardwarePropertyDevices,
        kAudioObjectPropertyScopeGlobal,
        kAudioObjectPropertyElementMain
    };
    UInt32 dataSize = 0;
    if (AudioObjectGetPropertyDataSize(kAudioObjectSystemObject, &addr, 0, nullptr, &dataSize) != noErr || dataSize == 0) {
        return 0;
    }
    UInt32 devCount = dataSize / sizeof(AudioDeviceID);
    std::vector<AudioDeviceID> devIds(devCount);
    if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &addr, 0, nullptr, &dataSize, devIds.data()) != noErr) {
        return 0;
    }

    AudioDeviceID defIn = LookupCoreAudioDeviceByUID(nil, true);
    AudioDeviceID defOut = LookupCoreAudioDeviceByUID(nil, false);

    int32_t written = 0;
    for (AudioDeviceID devId : devIds) {
        if (written >= maxCount) {
            break;
        }
        CFStringRef cfUid = nullptr;
        UInt32 uidSize = sizeof(cfUid);
        AudioObjectPropertyAddress uidAddr = {
            kAudioDevicePropertyDeviceUID,
            kAudioObjectPropertyScopeGlobal,
            kAudioObjectPropertyElementMain
        };
        if (AudioObjectGetPropertyData(devId, &uidAddr, 0, nullptr, &uidSize, &cfUid) != noErr || !cfUid) {
            continue;
        }
        NSString *uidStr = (__bridge_transfer NSString *)cfUid;

        CFStringRef cfName = nullptr;
        UInt32 nameSize = sizeof(cfName);
        AudioObjectPropertyAddress nameAddr = {
            kAudioObjectPropertyName,
            kAudioObjectPropertyScopeGlobal,
            kAudioObjectPropertyElementMain
        };
        NSString *nameStr = uidStr;
        if (AudioObjectGetPropertyData(devId, &nameAddr, 0, nullptr, &nameSize, &cfName) == noErr && cfName) {
            nameStr = (__bridge_transfer NSString *)cfName;
        }

        const bool hasIn = DeviceHasChannels(devId, true);
        const bool hasOut = DeviceHasChannels(devId, false);

        auto appendEntry = [&](bool isInput) {
            if (written >= maxCount) {
                return;
            }
            GGAudioDeviceInfo &slot = outDevices[written++];
            memset(&slot, 0, sizeof(slot));
            strncpy(slot.uid, uidStr.UTF8String ?: "", sizeof(slot.uid) - 1);
            strncpy(slot.name, nameStr.UTF8String ?: "Audio Device", sizeof(slot.name) - 1);
            slot.isInput = isInput;
            slot.isDefault = isInput ? (devId == defIn) : (devId == defOut);
        };

        if (hasIn) {
            appendEntry(true);
        }
        if (hasOut) {
            appendEntry(false);
        }
    }
    return written;
}

GGCallRef _Nullable gg_call_create(const GGCallStartParams * _Nonnull params, GGCallCallbacks callbacks) {
    if (!params || !params->version || !params->encryptionKey) {
        return nullptr;
    }
    EnsureRegistered();

    auto handle = std::make_unique<GGCallOpaque>();
    handle->callbacks = callbacks;

    NSString *inUid = params->inputDeviceUID ? [NSString stringWithUTF8String:params->inputDeviceUID] : nil;
    NSString *outUid = params->outputDeviceUID ? [NSString stringWithUTF8String:params->outputDeviceUID] : nil;
    GGMacAudioDevice *audioDevice = [[GGMacAudioDevice alloc] initWithInputUID:inUid outputUID:outUid];
    handle->audioDevice = audioDevice;

    auto keyArray = std::make_shared<std::array<uint8_t, tgcalls::EncryptionKey::kSize>>();
    memcpy(keyArray->data(), params->encryptionKey, tgcalls::EncryptionKey::kSize);

    auto alive = handle->alive;

    handle->remoteVideoSink = std::make_shared<GGVideoSink>(alive, [alive, callbacks](CVPixelBufferRef pb, int32_t rot) {
        if (alive->load(std::memory_order_acquire) && callbacks.onVideoFrame) {
            callbacks.onVideoFrame(callbacks.context, pb, rot, false);
        }
    });
    handle->localVideoSink = std::make_shared<GGVideoSink>(alive, [alive, callbacks](CVPixelBufferRef pb, int32_t rot) {
        if (alive->load(std::memory_order_acquire) && callbacks.onVideoFrame) {
            callbacks.onVideoFrame(callbacks.context, pb, rot, true);
        }
    });

    if (params->startWithVideo) {
        std::string camId = params->cameraDeviceId ? std::string(params->cameraDeviceId) : std::string();
        auto cap = tgcalls::VideoCaptureInterface::Create(tgcalls::StaticThreads::getThreads(), camId, false);
        if (cap) {
            handle->videoCapture = std::shared_ptr<tgcalls::VideoCaptureInterface>(std::move(cap));
            handle->videoCapture->setOutput(handle->localVideoSink);
            handle->videoCapture->setState(tgcalls::VideoState::Active);
        }
    }

    tgcalls::Descriptor descriptor = {
        .version = std::string(params->version),
        .config = tgcalls::Config{
            .initializationTimeout = params->initTimeout > 0 ? params->initTimeout : 30.0,
            .receiveTimeout = params->receiveTimeout > 0 ? params->receiveTimeout : 10.0,
            .dataSaving = tgcalls::DataSaving::Never,
            .enableP2P = params->allowP2P,
            .allowTCP = params->allowTCP,
            .enableAEC = false, // Handled in hardware by macOS VoiceProcessingIO when active
            .enableNS = true,
            .enableAGC = true,
            .enableVolumeControl = true,
            .maxApiLayer = params->maxApiLayer > 0 ? params->maxApiLayer : tgcalls::Meta::MaxLayer(),
            .enableHighBitrateVideo = true,
            .customParameters = params->customParameters ? std::string(params->customParameters) : std::string(),
        },
        .encryptionKey = tgcalls::EncryptionKey(std::move(keyArray), params->isOutgoing),
        .mediaDevicesConfig = tgcalls::MediaDevicesConfig{
            .audioInputId = params->inputDeviceUID ? std::string(params->inputDeviceUID) : std::string(),
            .audioOutputId = params->outputDeviceUID ? std::string(params->outputDeviceUID) : std::string(),
            .inputVolume = 1.f,
            .outputVolume = 1.f,
        },
        .videoCapture = handle->videoCapture,
        .stateUpdated = [alive, callbacks](tgcalls::State state) {
            if (alive->load(std::memory_order_acquire) && callbacks.onStateUpdated) {
                callbacks.onStateUpdated(callbacks.context, static_cast<int32_t>(state));
            }
        },
        .signalBarsUpdated = [alive, callbacks](int bars) {
            if (alive->load(std::memory_order_acquire) && callbacks.onSignalBarsUpdated) {
                callbacks.onSignalBarsUpdated(callbacks.context, static_cast<int32_t>(bars));
            }
        },
        .audioLevelUpdated = [alive, callbacks](float level) {
            if (alive->load(std::memory_order_acquire) && callbacks.onAudioLevelUpdated) {
                callbacks.onAudioLevelUpdated(callbacks.context, level);
            }
        },
        .remoteMediaStateUpdated = [alive, callbacks](tgcalls::AudioState audio, tgcalls::VideoState video) {
            if (alive->load(std::memory_order_acquire) && callbacks.onRemoteMediaStateUpdated) {
                callbacks.onRemoteMediaStateUpdated(
                    callbacks.context,
                    static_cast<int32_t>(audio),
                    static_cast<int32_t>(video)
                );
            }
        },
        .signalingDataEmitted = [alive, callbacks](const std::vector<uint8_t> &data) {
            if (alive->load(std::memory_order_acquire) && callbacks.onSignalingDataEmitted && !data.empty()) {
                callbacks.onSignalingDataEmitted(callbacks.context, data.data(), static_cast<int32_t>(data.size()));
            }
        },
        .createAudioDeviceModule = [audioDevice](webrtc::TaskQueueFactory *) -> webrtc::scoped_refptr<webrtc::AudioDeviceModule> {
            return webrtc::CreateAudioDeviceModule(audioDevice);
        },
    };

    if (params->endpoints && params->endpointCount > 0) {
        descriptor.endpoints.reserve(static_cast<size_t>(params->endpointCount));
        for (int32_t i = 0; i < params->endpointCount; ++i) {
            const GGCallEndpoint &src = params->endpoints[i];
            tgcalls::Endpoint ep = {};
            ep.endpointId = src.endpointId;
            ep.host.ipv4 = src.ipv4 ? std::string(src.ipv4) : std::string();
            ep.host.ipv6 = src.ipv6 ? std::string(src.ipv6) : std::string();
            ep.port = src.port;
            ep.type = tgcalls::EndpointType::UdpRelay;
            memcpy(ep.peerTag, src.peerTag, 16);
            descriptor.endpoints.push_back(std::move(ep));
        }
    }

    if (params->rtcServers && params->rtcServerCount > 0) {
        descriptor.rtcServers.reserve(static_cast<size_t>(params->rtcServerCount));
        for (int32_t i = 0; i < params->rtcServerCount; ++i) {
            const GGRtcServer &src = params->rtcServers[i];
            tgcalls::RtcServer srv = {};
            srv.id = src.id;
            srv.host = src.host ? std::string(src.host) : std::string();
            srv.port = src.port;
            srv.login = src.login ? std::string(src.login) : std::string();
            srv.password = src.password ? std::string(src.password) : std::string();
            srv.isTurn = src.isTurn;
            srv.isTcp = src.isTcp;
            descriptor.rtcServers.push_back(std::move(srv));
        }
    }

    // Fall back to newest registered version if the peer negotiated a version alias not directly in Meta
    std::string chosenVersion(params->version);
    handle->instance = tgcalls::Meta::Create(chosenVersion, std::move(descriptor));
    if (!handle->instance) {
        return nullptr;
    }

    if (params->isMuted) {
        handle->instance->setMuteMicrophone(true);
    }
    handle->instance->setIncomingVideoOutput(handle->remoteVideoSink);

    return handle.release();
}

void gg_call_receive_signaling(GGCallRef _Nonnull call, const uint8_t * _Nonnull data, int32_t length) {
    if (!call || !call->instance || !data || length <= 0) {
        return;
    }
    std::vector<uint8_t> vec(data, data + length);
    call->instance->receiveSignalingData(vec);
}

void gg_call_set_muted(GGCallRef _Nonnull call, bool muted) {
    if (!call || !call->instance) {
        return;
    }
    call->instance->setMuteMicrophone(muted);
}

void gg_call_set_speaker_muted(GGCallRef _Nonnull call, bool speakerMuted) {
    if (!call || !call->audioDevice) {
        return;
    }
    [call->audioDevice setSpeakerMuted:speakerMuted ? YES : NO];
}

void gg_call_set_video_enabled(
    GGCallRef _Nonnull call,
    bool enabled,
    bool isScreencast,
    const char * _Nullable deviceId
) {
    if (!call || !call->instance) {
        return;
    }
    std::string dev = deviceId ? std::string(deviceId) : std::string();
    if (enabled) {
        if (!call->videoCapture) {
            auto created = tgcalls::VideoCaptureInterface::Create(
                tgcalls::StaticThreads::getThreads(),
                dev,
                isScreencast
            );
            if (!created) {
                return;
            }
            call->videoCapture = std::shared_ptr<tgcalls::VideoCaptureInterface>(std::move(created));
            call->videoCapture->setOutput(call->localVideoSink);
        } else {
            call->videoCapture->switchToDevice(dev, isScreencast);
        }
        call->videoCapture->setState(tgcalls::VideoState::Active);
        call->instance->setVideoCapture(call->videoCapture);
        call->instance->sendVideoDeviceUpdated();
    } else if (call->videoCapture) {
        call->videoCapture->setState(tgcalls::VideoState::Inactive);
        call->instance->setVideoCapture(nullptr);
    }
}

void gg_call_set_audio_devices(
    GGCallRef _Nonnull call,
    const char * _Nullable inputUID,
    const char * _Nullable outputUID
) {
    if (!call) {
        return;
    }
    NSString *inStr = inputUID ? [NSString stringWithUTF8String:inputUID] : nil;
    NSString *outStr = outputUID ? [NSString stringWithUTF8String:outputUID] : nil;
    [call->audioDevice updateInputUID:inStr outputUID:outStr];
}

void gg_call_destroy(GGCallRef _Nonnull call) {
    if (!call) {
        return;
    }
    call->alive->store(false, std::memory_order_release);
    if (call->videoCapture) {
        call->videoCapture->setState(tgcalls::VideoState::Inactive);
    }
    if (call->instance) {
        call->instance->stop([](tgcalls::FinalState) {});
        call->instance.reset();
    }
    [call->audioDevice terminateDevice];
    delete call;
}

// MARK: - Group Voice & Video Calls

GGGroupCallRef _Nullable gg_group_call_create(
    bool startMuted,
    bool noiseSuppression,
    const char * _Nullable inputUID,
    const char * _Nullable outputUID,
    GGGroupCallCallbacks callbacks
) {
    EnsureRegistered();

    auto handle = std::make_unique<GGGroupCallOpaque>();
    handle->callbacks = callbacks;
    auto alive = handle->alive;

    NSString *inStr = inputUID ? [NSString stringWithUTF8String:inputUID] : nil;
    NSString *outStr = outputUID ? [NSString stringWithUTF8String:outputUID] : nil;
    GGMacAudioDevice *audioDevice = [[GGMacAudioDevice alloc] initWithInputUID:inStr outputUID:outStr];
    handle->audioDevice = audioDevice;

    handle->localVideoSink = std::make_shared<GGVideoSink>(alive, [alive, callbacks](CVPixelBufferRef pb, int32_t rot) {
        if (alive->load(std::memory_order_acquire) && callbacks.onVideoFrame) {
            callbacks.onVideoFrame(callbacks.context, "local", pb, rot, true);
        }
    });

    tgcalls::GroupInstanceDescriptor desc;
    desc.threads = tgcalls::StaticThreads::getThreads();
    desc.config.need_log = false;
    desc.initialEnableNoiseSuppression = noiseSuppression;
    desc.initialInputDeviceId = inputUID ? std::string(inputUID) : std::string();
    desc.initialOutputDeviceId = outputUID ? std::string(outputUID) : std::string();
    desc.createAudioDeviceModule = [audioDevice](webrtc::TaskQueueFactory *) -> webrtc::scoped_refptr<webrtc::AudioDeviceModule> {
        return webrtc::CreateAudioDeviceModule(audioDevice);
    };
    desc.networkStateUpdated = [alive, callbacks](tgcalls::GroupNetworkState state) {
        if (alive->load(std::memory_order_acquire) && callbacks.onNetworkStateUpdated) {
            callbacks.onNetworkStateUpdated(callbacks.context, state.isConnected, state.isTransitioningFromBroadcastToRtc);
        }
    };
    desc.audioLevelsUpdated = [alive, callbacks](const tgcalls::GroupLevelsUpdate &levels) {
        if (!alive->load(std::memory_order_acquire) || !callbacks.onAudioLevelsUpdated || levels.updates.empty()) {
            return;
        }
        const size_t n = levels.updates.size();
        std::vector<uint32_t> ssrcs(n);
        std::vector<float> vals(n);
        std::vector<uint8_t> voiceBytes(n);
        for (size_t i = 0; i < n; ++i) {
            ssrcs[i] = levels.updates[i].ssrc;
            vals[i] = levels.updates[i].value.level;
            voiceBytes[i] = levels.updates[i].value.voice ? 1 : 0;
        }
        callbacks.onAudioLevelsUpdated(
            callbacks.context,
            ssrcs.data(),
            vals.data(),
            reinterpret_cast<const bool *>(voiceBytes.data()),
            static_cast<int32_t>(n)
        );
    };

    handle->instance = std::make_unique<tgcalls::GroupInstanceCustomImpl>(std::move(desc));
    handle->instance->setIsMuted(startMuted);
    return handle.release();
}

void gg_group_call_emit_join_payload(GGGroupCallRef _Nonnull call) {
    if (!call || !call->instance) {
        return;
    }
    auto alive = call->alive;
    auto callbacks = call->callbacks;
    call->instance->emitJoinPayload([alive, callbacks](const tgcalls::GroupJoinPayload &payload) {
        if (alive->load(std::memory_order_acquire) && callbacks.onJoinPayload) {
            callbacks.onJoinPayload(callbacks.context, payload.audioSsrc, payload.json.c_str());
        }
    });
}

void gg_group_call_set_join_response(GGGroupCallRef _Nonnull call, const char * _Nonnull payloadJson) {
    if (!call || !call->instance || !payloadJson) {
        return;
    }
    call->instance->setConnectionMode(tgcalls::GroupConnectionMode::GroupConnectionModeRtc, true, true);
    call->instance->setJoinResponsePayload(std::string(payloadJson));
}

void gg_group_call_remove_ssrcs(GGGroupCallRef _Nonnull call, const uint32_t * _Nonnull ssrcs, int32_t count) {
    if (!call || !call->instance || !ssrcs || count <= 0) {
        return;
    }
    std::vector<uint32_t> vec(ssrcs, ssrcs + count);
    call->instance->removeSsrcs(std::move(vec));
}

void gg_group_call_set_muted(GGGroupCallRef _Nonnull call, bool muted) {
    if (!call || !call->instance) {
        return;
    }
    call->instance->setIsMuted(muted);
}

void gg_group_call_set_noise_suppression(GGGroupCallRef _Nonnull call, bool enabled) {
    if (!call || !call->instance) {
        return;
    }
    call->instance->setIsNoiseSuppressionEnabled(enabled);
}

void gg_group_call_set_volume(GGGroupCallRef _Nonnull call, uint32_t ssrc, double volume) {
    if (!call || !call->instance) {
        return;
    }
    call->instance->setVolume(ssrc, volume);
}

void gg_group_call_set_video_enabled(
    GGGroupCallRef _Nonnull call,
    bool enabled,
    bool isScreencast,
    const char * _Nullable deviceId
) {
    if (!call || !call->instance) {
        return;
    }
    std::string dev = deviceId ? std::string(deviceId) : std::string();
    if (enabled) {
        if (!call->videoCapture) {
            auto created = tgcalls::VideoCaptureInterface::Create(
                tgcalls::StaticThreads::getThreads(),
                dev,
                isScreencast
            );
            if (!created) {
                return;
            }
            call->videoCapture = std::shared_ptr<tgcalls::VideoCaptureInterface>(std::move(created));
            call->videoCapture->setOutput(call->localVideoSink);
        } else {
            call->videoCapture->switchToDevice(dev, isScreencast);
        }
        call->videoCapture->setState(tgcalls::VideoState::Active);
        call->instance->setVideoCapture(call->videoCapture);
    } else if (call->videoCapture) {
        call->videoCapture->setState(tgcalls::VideoState::Inactive);
        call->instance->setVideoCapture(nullptr);
    }
}

void gg_group_call_set_requested_video_channels(
    GGGroupCallRef _Nonnull call,
    const GGGroupVideoRequest * _Nullable requests,
    int32_t count
) {
    if (!call || !call->instance) {
        return;
    }
    std::vector<tgcalls::VideoChannelDescription> channels;
    std::map<std::string, std::shared_ptr<GGVideoSink>> activeSinks;
    auto alive = call->alive;
    auto callbacks = call->callbacks;

    if (requests && count > 0) {
        channels.reserve(static_cast<size_t>(count));
        for (int32_t i = 0; i < count; ++i) {
            const GGGroupVideoRequest &req = requests[i];
            if (!req.endpointId) {
                continue;
            }
            std::string ep(req.endpointId);
            tgcalls::VideoChannelDescription desc;
            desc.endpointId = ep;
            desc.audioSsrc = req.audioSsrc;
            desc.userId = req.userId;
            desc.minQuality = tgcalls::VideoChannelDescription::Quality::Medium;
            desc.maxQuality = tgcalls::VideoChannelDescription::Quality::Full;

            if (req.groups && req.groupCount > 0) {
                for (int32_t g = 0; g < req.groupCount; ++g) {
                    const GGGroupSsrcGroup &srcGroup = req.groups[g];
                    if (!srcGroup.semantics || !srcGroup.ssrcs || srcGroup.ssrcCount <= 0) {
                        continue;
                    }
                    tgcalls::MediaSsrcGroup mg;
                    mg.semantics = std::string(srcGroup.semantics);
                    mg.ssrcs.assign(srcGroup.ssrcs, srcGroup.ssrcs + srcGroup.ssrcCount);
                    desc.ssrcGroups.push_back(std::move(mg));
                }
            }
            channels.push_back(std::move(desc));

            auto existing = call->remoteSinksByEndpoint.find(ep);
            std::shared_ptr<GGVideoSink> sink;
            if (existing != call->remoteSinksByEndpoint.end()) {
                sink = existing->second;
            } else {
                sink = std::make_shared<GGVideoSink>(alive, [alive, callbacks, ep](CVPixelBufferRef pb, int32_t rot) {
                    if (alive->load(std::memory_order_acquire) && callbacks.onVideoFrame) {
                        callbacks.onVideoFrame(callbacks.context, ep.c_str(), pb, rot, false);
                    }
                });
                call->instance->addIncomingVideoOutput(ep, sink);
            }
            activeSinks[ep] = sink;
        }
    }

    call->remoteSinksByEndpoint = std::move(activeSinks);
    call->instance->setRequestedVideoChannels(std::move(channels));
}

void gg_group_call_set_audio_devices(
    GGGroupCallRef _Nonnull call,
    const char * _Nullable inputUID,
    const char * _Nullable outputUID
) {
    if (!call) {
        return;
    }
    NSString *inStr = inputUID ? [NSString stringWithUTF8String:inputUID] : nil;
    NSString *outStr = outputUID ? [NSString stringWithUTF8String:outputUID] : nil;
    [call->audioDevice updateInputUID:inStr outputUID:outStr];
}

void gg_group_call_destroy(GGGroupCallRef _Nonnull call) {
    if (!call) {
        return;
    }
    call->alive->store(false, std::memory_order_release);
    if (call->videoCapture) {
        call->videoCapture->setState(tgcalls::VideoState::Inactive);
    }
    call->remoteSinksByEndpoint.clear();
    if (call->instance) {
        call->instance->stop([] {});
        call->instance.reset();
    }
    [call->audioDevice terminateDevice];
    delete call;
}

} // extern "C"

// MARK: - Audio self-test

namespace {

class GGSelfTestTransport final : public webrtc::AudioTransport {
public:
    std::atomic<int> playCalls{0};
    std::atomic<int> recordCalls{0};
    std::atomic<int> peak{0};
    std::atomic<uint32_t> playRate{0};
    std::atomic<int> playChannels{0};
    double phase = 0;

    int32_t RecordedDataIsAvailable(const void *audioSamples, size_t nSamples, size_t nBytesPerSample, size_t nChannels,
                                    uint32_t samplesPerSec, uint32_t, int32_t, uint32_t currentMicLevel, bool,
                                    uint32_t &newMicLevel) override {
        recordCalls++;
        newMicLevel = currentMicLevel;
        if (nBytesPerSample == 2 && audioSamples) {
            const auto *p = static_cast<const int16_t *>(audioSamples);
            int localPeak = peak.load();
            for (size_t i = 0; i < nSamples * nChannels; ++i) {
                localPeak = std::max(localPeak, std::abs(static_cast<int>(p[i])));
            }
            peak.store(localPeak);
        }
        (void)samplesPerSec;
        return 0;
    }

    int32_t NeedMorePlayData(size_t nSamples, size_t nBytesPerSample, size_t nChannels, uint32_t samplesPerSec,
                             void *audioSamples, size_t &nSamplesOut, int64_t *elapsed, int64_t *ntp) override {
        playCalls++;
        playRate.store(samplesPerSec);
        playChannels.store(static_cast<int>(nChannels));
        auto *p = static_cast<int16_t *>(audioSamples);
        const double step = 2.0 * M_PI * 440.0 / std::max<uint32_t>(samplesPerSec, 8000);
        for (size_t i = 0; i < nSamples; ++i) {
            const auto v = static_cast<int16_t>(std::sin(phase) * 6000.0);
            phase += step;
            for (size_t c = 0; c < nChannels; ++c) { p[i * nChannels + c] = v; }
        }
        (void)nBytesPerSample;
        nSamplesOut = nSamples;
        if (elapsed) { *elapsed = 0; }
        if (ntp) { *ntp = 0; }
        return 0;
    }

    void PullRenderData(int, int, size_t, size_t, void *, int64_t *, int64_t *) override {}
};

} // namespace

int32_t gg_audio_selftest(double seconds, char *report, int32_t capacity) {
    {
        std::lock_guard<std::mutex> lock(gAudioDiagMutex);
        gAudioDiag.clear();
    }
    std::string out;
    @autoreleasepool {
        GGMacAudioDevice *device = [[GGMacAudioDevice alloc] initWithInputUID:nil outputUID:nil];
        auto adm = webrtc::CreateAudioDeviceModule(device);
        if (!adm) {
            out += "CreateAudioDeviceModule returned null\n";
        } else {
            GGSelfTestTransport transport;
            out += "Init=" + std::to_string(adm->Init()) + "\n";
            out += "RegisterAudioCallback=" + std::to_string(adm->RegisterAudioCallback(&transport)) + "\n";
            out += "InitPlayout=" + std::to_string(adm->InitPlayout()) + "\n";
            out += "StartPlayout=" + std::to_string(adm->StartPlayout()) + "\n";
            out += "InitRecording=" + std::to_string(adm->InitRecording()) + "\n";
            out += "StartRecording=" + std::to_string(adm->StartRecording()) + "\n";
            [NSThread sleepForTimeInterval:seconds];
            out += "playCalls=" + std::to_string(transport.playCalls.load())
                + " rate=" + std::to_string(transport.playRate.load())
                + " channels=" + std::to_string(transport.playChannels.load()) + "\n";
            out += "recordCalls=" + std::to_string(transport.recordCalls.load())
                + " inputPeak=" + std::to_string(transport.peak.load()) + "\n";
            adm->StopPlayout();
            adm->StopRecording();
            adm->Terminate();
        }
    }
    {
        std::lock_guard<std::mutex> lock(gAudioDiagMutex);
        out += gAudioDiag;
    }
    if (report && capacity > 0) {
        std::strncpy(report, out.c_str(), static_cast<size_t>(capacity - 1));
        report[capacity - 1] = 0;
    }
    return 0;
}
