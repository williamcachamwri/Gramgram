#ifndef TDESKTOP_BRIDGE_H
#define TDESKTOP_BRIDGE_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct GGBackendSnapshot {
    bool repositoryPresent;
    bool mtprotoPresent;
    bool dataLayerPresent;
    bool storageLayerPresent;
    bool macPlatformPresent;
    bool localTDataDetected;
    bool tdjsonLibraryAvailable;
    int32_t backendHeaderCount;
    int32_t backendSourceCount;
    int32_t localEncryptIterCount;
    int32_t localEncryptSaltSize;
    int32_t autoSearchTimeoutMs;
    int32_t maxSelectedItems;
    int32_t defaultApiId;
    char defaultApiHash[64];
    char guidString[64];
    char resolvedRepoPath[512];
    char tdjsonPath[512];
} GGBackendSnapshot;

/// Inspects the untouched tdesktop sparse checkout and linked TDLib engine without mutating any file.
GGBackendSnapshot gg_inspect_tdesktop_backend(const char * _Nullable workspaceHintPath);

/// Creates a new TDLib client identifier via TDLib 1.8 native C interface.
int32_t gg_td_create_client_id(void);

/// Sends a JSON-serialized request to TDLib for the given client identifier (thread-safe).
void gg_td_send(int32_t clientId, const char * _Nonnull jsonRequest);

/// Receives the next JSON-serialized TDLib update or response across clients, waiting up to Must only be
/// `timeoutSeconds`. called from one dedicated receiver thread.
const char * _Nullable gg_td_receive(double timeoutSeconds);

/// Executes a synchronous TDLib JSON request (e.g. setLogVerbosityLevel, parseTextEntities).
const char * _Nullable gg_td_execute(const char * _Nonnull jsonRequest);

/// Configures TDLib internal logging to verbosity level 1 (errors only) so stdout/stderr stay quiet.
void gg_td_configure_quiet_logging(void);

#ifdef __cplusplus
}
#endif

#endif /* TDESKTOP_BRIDGE_H */
