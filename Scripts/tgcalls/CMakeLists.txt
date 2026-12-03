cmake_minimum_required(VERSION 3.21)
project(gramgram_tgcalls LANGUAGES C CXX OBJC OBJCXX)

# Builds the tgcalls VoIP & group-call library for macOS matching tdesktop's lib_tgcalls.cmake,
# bundling desktop-app/rnnoise (with opus symbol-collision prefixing) directly into libtgcalls.a.

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

find_package(tg_owt REQUIRED)

set(BREW_PREFIX "/opt/homebrew" CACHE PATH "Homebrew prefix")
set(OPENSSL_ROOT_DIR "${BREW_PREFIX}/opt/openssl@3")
find_package(OpenSSL REQUIRED)

set(TG "${TGCALLS_ROOT}/tgcalls")
set(RN "${RNNOISE_ROOT}")

# 1. rnnoise object library with desktop-app's symbol-prefix map so it never collides with libopus / tg_owt.
set(RNNOISE_SOURCES
    ${RN}/src/celt_lpc.c
    ${RN}/src/denoise.c
    ${RN}/src/kiss_fft.c
    ${RN}/src/pitch.c
    ${RN}/src/rnn.c
    ${RN}/src/rnn_data.c
    ${RN}/src/rnn_reader.c
)
add_library(rnnoise_obj OBJECT ${RNNOISE_SOURCES})
target_include_directories(rnnoise_obj PUBLIC ${RN}/include PRIVATE ${RN}/src)
set(RNNOISE_CONFLICTING_NAMES
    _celt_autocorr celt_fir celt_iir _celt_lpc celt_pitch_xcorr
    compute_band_corr compute_band_energy compute_dense compute_gru compute_rnn
    interp_band_gain opus_fft_alloc opus_fft_alloc_arch_c opus_fft_alloc_twiddles
    opus_fft_c opus_fft_free opus_fft_free_arch_c opus_fft_impl opus_ifft_c
    pitch_downsample pitch_filter pitch_search remove_doubling
)
set(RNNOISE_PREFIX_DEFS _USE_MATH_DEFINES)
foreach(sym ${RNNOISE_CONFLICTING_NAMES})
    list(APPEND RNNOISE_PREFIX_DEFS "${sym}=rnnoise_${sym}")
endforeach()
target_compile_definitions(rnnoise_obj PRIVATE ${RNNOISE_PREFIX_DEFS})

# 2. Explicit tdesktop lib_tgcalls.cmake source list (avoids globbing test or unused compat files).
set(TGCALLS_SOURCES
    ${TG}/Instance.cpp
    ${TG}/AudioDeviceHelper.cpp
    ${TG}/ChannelManager.cpp
    ${TG}/CodecSelectHelper.cpp
    ${TG}/CryptoHelper.cpp
    ${TG}/EncryptedConnection.cpp
    ${TG}/FakeAudioDeviceModule.cpp
    ${TG}/FieldTrialsConfig.cpp
    ${TG}/InstanceImpl.cpp
    ${TG}/LogSinkImpl.cpp
    ${TG}/Manager.cpp
    ${TG}/MediaManager.cpp
    ${TG}/Message.cpp
    ${TG}/NetworkManager.cpp
    ${TG}/SctpDataChannelProviderInterfaceImpl.cpp
    ${TG}/StaticThreads.cpp
    ${TG}/TurnCustomizerImpl.cpp
    ${TG}/VideoCaptureInterface.cpp
    ${TG}/VideoCaptureInterfaceImpl.cpp

    ${TG}/utils/gzip.cpp

    ${TG}/v2/ContentNegotiation.cpp
    ${TG}/v2/CustomDcSctpSocket.cpp
    ${TG}/v2/DirectNetworkingImpl.cpp
    ${TG}/v2/ExternalSignalingConnection.cpp
    ${TG}/v2/InstanceV2ReferenceImpl.cpp
    ${TG}/v2/InstanceV2Impl.cpp
    ${TG}/v2/MtProtoIceTransport.cpp
    ${TG}/v2/NativeNetworkingImpl.cpp
    ${TG}/v2/RawTcpSocket.cpp
    ${TG}/v2/ReflectorPort.cpp
    ${TG}/v2/ReflectorRelayPortFactory.cpp
    ${TG}/v2/Signaling.cpp
    ${TG}/v2/SignalingConnection.cpp
    ${TG}/v2/SignalingEncryption.cpp
    ${TG}/v2/SignalingSctpConnection.cpp

    ${TG}/desktop_capturer/DesktopCaptureSource.cpp
    ${TG}/desktop_capturer/DesktopCaptureSourceHelper.cpp
    ${TG}/desktop_capturer/DesktopCaptureSourceManager.cpp

    ${TG}/group/AVIOContextImpl.cpp
    ${TG}/group/AudioStreamingPart.cpp
    ${TG}/group/AudioStreamingPartInternal.cpp
    ${TG}/group/AudioStreamingPartPersistentDecoder.cpp
    ${TG}/group/GroupInstanceCustomImpl.cpp
    ${TG}/group/GroupJoinPayloadInternal.cpp
    ${TG}/group/GroupNetworkManager.cpp
    ${TG}/group/StreamingAudioRenderer.cpp
    ${TG}/group/StreamingMediaContext.cpp
    ${TG}/group/VideoStreamingPart.cpp

    ${TG}/platform/darwin/CustomSimulcastEncoderAdapter.cpp
    ${TG}/platform/darwin/DarwinFFMpeg.mm
    ${TG}/platform/darwin/DarwinInterface.mm
    ${TG}/platform/darwin/DarwinVideoSource.mm
    ${TG}/platform/darwin/DesktopSharingCapturer.mm
    ${TG}/platform/darwin/ExtractCVPixelBuffer.mm
    ${TG}/platform/darwin/h265_nalu_rewriter.cc
    ${TG}/platform/darwin/objc_video_encoder_factory.mm
    ${TG}/platform/darwin/objc_video_decoder_factory.mm
    ${TG}/platform/darwin/RTCCodecSpecificInfoH265.mm
    ${TG}/platform/darwin/RTCH265ProfileLevelId.mm
    ${TG}/platform/darwin/TGCMIOCapturer.m
    ${TG}/platform/darwin/TGCMIODevice.mm
    ${TG}/platform/darwin/TGRTCCVPixelBuffer.mm
    ${TG}/platform/darwin/TGRTCDefaultVideoDecoderFactory.mm
    ${TG}/platform/darwin/TGRTCDefaultVideoEncoderFactory.mm
    ${TG}/platform/darwin/TGRTCVideoDecoderH264.mm
    ${TG}/platform/darwin/TGRTCVideoDecoderH265.mm
    ${TG}/platform/darwin/TGRTCVideoEncoderH264.mm
    ${TG}/platform/darwin/TGRTCVideoEncoderH265.mm
    ${TG}/platform/darwin/VideoCameraCapturerMac.mm
    ${TG}/platform/darwin/VideoCapturerInterfaceImpl.mm
    ${TG}/platform/darwin/VideoCMIOCapture.mm

    ${TG}/third-party/json11.cpp
)

add_library(tgcalls STATIC ${TGCALLS_SOURCES} $<TARGET_OBJECTS:rnnoise_obj>)

target_include_directories(tgcalls
    PUBLIC ${TGCALLS_ROOT}
    PRIVATE ${TG}
    PRIVATE ${RN}/include
    PRIVATE ${BREW_PREFIX}/opt/ffmpeg@8/include
    PRIVATE ${BREW_PREFIX}/opt/opus/include
)

target_compile_definitions(tgcalls
    PUBLIC TGCALLS_USE_STD_OPTIONAL
    PRIVATE WEBRTC_APP_TDESKTOP RTC_ENABLE_H265 RTC_ENABLE_VP9
)

target_compile_options(tgcalls PRIVATE
    -fobjc-arc
    -Wno-deprecated-volatile -Wno-ambiguous-reversed-operator -Wno-deprecated-declarations
    -Wno-unqualified-std-cast-call -Wno-unused-function -Wno-deprecated-builtins
)

target_link_libraries(tgcalls PUBLIC tg_owt::tg_owt OpenSSL::Crypto OpenSSL::SSL)

install(TARGETS tgcalls ARCHIVE DESTINATION lib)
