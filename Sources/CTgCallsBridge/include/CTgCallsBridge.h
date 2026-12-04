#ifndef CTGCALLS_BRIDGE_H
#define CTGCALLS_BRIDGE_H

#include <CoreVideo/CoreVideo.h>
#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct GGCallOpaque *GGCallRef;
typedef struct GGGroupCallOpaque *GGGroupCallRef;

typedef struct GGAudioDeviceInfo {
    char uid[128];
    char name[128];
    bool isInput;
    bool isDefault;
} GGAudioDeviceInfo;

typedef struct GGCallEndpoint {
    int64_t endpointId;
    const char * _Nullable ipv4;
    const char * _Nullable ipv6;
    uint16_t port;
    uint8_t peerTag[16];
} GGCallEndpoint;

typedef struct GGRtcServer {
    uint8_t id;
    const char * _Nonnull host;
    uint16_t port;
    const char * _Nullable login;
    const char * _Nullable password;
    bool isTurn;
    bool isTcp;
} GGRtcServer;

typedef struct GGCallStartParams {
    const char * _Nonnull version;
    int32_t maxApiLayer;
    bool allowP2P;
    bool allowTCP;
    bool isOutgoing;
    bool startWithVideo;
    bool isMuted;
    double initTimeout;
    double receiveTimeout;
    const uint8_t * _Nonnull encryptionKey; // 256 bytes
    const char * _Nullable customParameters;
    const char * _Nullable inputDeviceUID;
    const char * _Nullable outputDeviceUID;
    const char * _Nullable cameraDeviceId;
    const GGCallEndpoint * _Nullable endpoints;
    int32_t endpointCount;
    const GGRtcServer * _Nullable rtcServers;
    int32_t rtcServerCount;
} GGCallStartParams;

typedef struct GGCallCallbacks {
    void * _Nullable context;
    void (* _Nullable onStateUpdated)(void * _Nullable ctx, int32_t state);
    void (* _Nullable onSignalBarsUpdated)(void * _Nullable ctx, int32_t bars);
    void (* _Nullable onAudioLevelUpdated)(void * _Nullable ctx, float level);
    void (* _Nullable onRemoteMediaStateUpdated)(void * _Nullable ctx, int32_t audioState, int32_t videoState);
    void (* _Nullable onSignalingDataEmitted)(void * _Nullable ctx, const uint8_t * _Nonnull data, int32_t length);
    void (* _Nullable onVideoFrame)(void * _Nullable ctx, CVPixelBufferRef _Nonnull pixelBuffer, int32_t rotationDegrees, bool isLocal);
} GGCallCallbacks;

typedef struct GGGroupSsrcGroup {
    const char * _Nonnull semantics;
    const uint32_t * _Nonnull ssrcs;
    int32_t ssrcCount;
} GGGroupSsrcGroup;

typedef struct GGGroupVideoRequest {
    const char * _Nonnull endpointId;
    uint32_t audioSsrc;
    int64_t userId;
    const GGGroupSsrcGroup * _Nullable groups;
    int32_t groupCount;
} GGGroupVideoRequest;

typedef struct GGGroupCallCallbacks {
    void * _Nullable context;
    void (* _Nullable onJoinPayload)(void * _Nullable ctx, uint32_t audioSsrc, const char * _Nonnull jsonPayload);
    void (* _Nullable onNetworkStateUpdated)(void * _Nullable ctx, bool isConnected, bool isTransitioning);
    void (* _Nullable onAudioLevelsUpdated)(
        void * _Nullable ctx,
        const uint32_t * _Nonnull ssrcs,
        const float * _Nonnull levels,
        const bool * _Nonnull voiceFlags,
        int32_t count
    );
    void (* _Nullable onVideoFrame)(
        void * _Nullable ctx,
        const char * _Nonnull endpointId,
        CVPixelBufferRef _Nonnull pixelBuffer,
        int32_t rotationDegrees,
        bool isLocal
    );
} GGGroupCallCallbacks;

/// Maximum MTProto/TDLib VoIP protocol layer supported by linked tgcalls implementations.
int32_t gg_tgcalls_max_layer(void);

/// Number of registered tgcalls library versions (ordered newest-first).
int32_t gg_tgcalls_version_count(void);

/// Null-terminated version string at `index` (`0 ..< gg_tgcalls_version_count()`).
const char * _Nullable gg_tgcalls_version_at(int32_t index);

/// Enumerates active macOS CoreAudio input and output devices into `outDevices`, returning count written.
int32_t gg_tgcalls_list_audio_devices(GGAudioDeviceInfo * _Nonnull outDevices, int32_t maxCount);

/// Creates and starts a direct call media instance (`tgcalls::Meta::Create`).
GGCallRef _Nullable gg_call_create(const GGCallStartParams * _Nonnull params, GGCallCallbacks callbacks);

/// Delivers raw TDLib `updateNewCallSignalingData` bytes to the active call instance.
void gg_call_receive_signaling(GGCallRef _Nonnull call, const uint8_t * _Nonnull data, int32_t length);

/// Mutes or unmutes outgoing microphone capture.
void gg_call_set_muted(GGCallRef _Nonnull call, bool muted);

/// Mutes or unmutes local speaker playout.
void gg_call_set_speaker_muted(GGCallRef _Nonnull call, bool speakerMuted);

/// Starts or stops outgoing camera or screen video capture.
void gg_call_set_video_enabled(
    GGCallRef _Nonnull call,
    bool enabled,
    bool isScreencast,
    const char * _Nullable deviceId
);

/// Switches CoreAudio input/output devices by CoreAudio UID (empty/null = macOS system default).
void gg_call_set_audio_devices(
    GGCallRef _Nonnull call,
    const char * _Nullable inputUID,
    const char * _Nullable outputUID
);

/// Stops and destroys the call instance cleanly.
void gg_call_destroy(GGCallRef _Nonnull call);

/// Creates a Telegram Group Voice/Video Chat WebRTC instance (`tgcalls::GroupInstanceCustomImpl`).
GGGroupCallRef _Nullable gg_group_call_create(
    bool startMuted,
    bool noiseSuppression,
    const char * _Nullable inputUID,
    const char * _Nullable outputUID,
    GGGroupCallCallbacks callbacks
);

/// Requests a WebRTC SDP join payload (`onJoinPayload`) to pass to TDLib `joinVideoChat`.
void gg_group_call_emit_join_payload(GGGroupCallRef _Nonnull call);

/// Feeds TDLib's `joinVideoChat` JSON response back into `GroupInstanceCustomImpl` and enters RTC mode.
void gg_group_call_set_join_response(GGGroupCallRef _Nonnull call, const char * _Nonnull payloadJson);

/// Removes departed participant SSRCs from the group call mixer.
void gg_group_call_remove_ssrcs(GGGroupCallRef _Nonnull call, const uint32_t * _Nonnull ssrcs, int32_t count);

/// Mutes or unmutes microphone in the group call.
void gg_group_call_set_muted(GGGroupCallRef _Nonnull call, bool muted);

/// Enables or disables `rnnoise` neural noise suppression in the group call.
void gg_group_call_set_noise_suppression(GGGroupCallRef _Nonnull call, bool enabled);

/// Adjusts per-participant playback volume (`0.0 ... 2.0`).
void gg_group_call_set_volume(GGGroupCallRef _Nonnull call, uint32_t ssrc, double volume);

/// Enables or disables outgoing camera or screen share in the group call.
void gg_group_call_set_video_enabled(
    GGGroupCallRef _Nonnull call,
    bool enabled,
    bool isScreencast,
    const char * _Nullable deviceId
);

/// Updates subscribed incoming participant video channels and attaches video sinks.
void gg_group_call_set_requested_video_channels(
    GGGroupCallRef _Nonnull call,
    const GGGroupVideoRequest * _Nullable requests,
    int32_t count
);

/// Switches CoreAudio input/output devices on an active group call.
void gg_group_call_set_audio_devices(
    GGGroupCallRef _Nonnull call,
    const char * _Nullable inputUID,
    const char * _Nullable outputUID
);

/// Stops and destroys the group call instance cleanly.
void gg_group_call_destroy(GGGroupCallRef _Nonnull call);

/// Plays a test tone and records for `seconds` through the same audio device the calls use, then writes a
/// human-readable report (audio unit statuses, callback counts, input peak) into `report`.
int32_t gg_audio_selftest(double seconds, char * _Nonnull report, int32_t capacity);

#ifdef __cplusplus
}
#endif

#endif /* CTGCALLS_BRIDGE_H */
