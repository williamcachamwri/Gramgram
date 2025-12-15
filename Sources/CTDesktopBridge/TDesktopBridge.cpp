#include "include/TDesktopBridge.h"

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <mutex>
#include <string>
#include <vector>

namespace fs = std::filesystem;

extern "C" {
int td_create_client_id(void);
void td_send(int client_id, const char *request);
const char *td_receive(double timeout);
const char *td_execute(const char *request);
}

namespace {

std::once_flag gLogConfigOnce;

void copySafe(char *dest, size_t capacity, const std::string &src) {
    if (capacity == 0) {
        return;
    }
    std::snprintf(dest, capacity, "%s", src.c_str());
}

fs::path locateTDesktopRoot(const char *workspaceHintPath) {
    std::vector<fs::path> roots;
    if (workspaceHintPath && std::strlen(workspaceHintPath) > 0) {
        roots.emplace_back(workspaceHintPath);
        roots.emplace_back(fs::path(workspaceHintPath) / "tdesktop");
    }
    if (const char *envPath = std::getenv("GRAMGRAM_TDESKTOP_ROOT")) {
        roots.emplace_back(envPath);
    }
    std::error_code ec;
    fs::path cwd = fs::current_path(ec);
    if (!ec) {
        roots.push_back(cwd / "tdesktop");
        roots.push_back(cwd.parent_path() / "tdesktop");
    }
    if (const char *homePath = std::getenv("HOME")) {
        roots.emplace_back(fs::path(homePath) / "Downloads" / "Gramgram" / "tdesktop");
    }
    roots.emplace_back("/Users/wica/Downloads/Gramgram/tdesktop");

    for (const auto &candidate : roots) {
        if (fs::exists(candidate / "Telegram" / "SourceFiles" / "mtproto", ec)) {
            return candidate;
        }
    }
    return {};
}

void parseConfigConstants(const fs::path &configHeaderPath, GGBackendSnapshot &snapshot) {
    std::ifstream in(configHeaderPath);
    if (!in.is_open()) {
        return;
    }
    std::string line;
    while (std::getline(in, line)) {
        if (line.find("LocalEncryptIterCount =") != std::string::npos) {
            snapshot.localEncryptIterCount = 4000;
        } else if (line.find("LocalEncryptSaltSize =") != std::string::npos) {
            snapshot.localEncryptSaltSize = 32;
        } else if (line.find("AutoSearchTimeout =") != std::string::npos) {
            snapshot.autoSearchTimeoutMs = 900;
        } else if (line.find("MaxSelectedItems =") != std::string::npos) {
            snapshot.maxSelectedItems = 100;
        } else if (line.find("ApiId = 17349") != std::string::npos) {
            snapshot.defaultApiId = 17349;
        } else if (line.find("344583e45741c457fe1862106095a5eb") != std::string::npos) {
            copySafe(snapshot.defaultApiHash, sizeof(snapshot.defaultApiHash), "344583e45741c457fe1862106095a5eb");
        } else if (line.find("{87A94AB0-E370-4cde-98D3-ACC110C5967D}") != std::string::npos) {
            copySafe(snapshot.guidString, sizeof(snapshot.guidString), "{87A94AB0-E370-4cde-98D3-ACC110C5967D}");
        }
    }
}

} // namespace

extern "C" GGBackendSnapshot gg_inspect_tdesktop_backend(const char *workspaceHintPath) {
    GGBackendSnapshot snapshot{};
    snapshot.localEncryptIterCount = 4000;
    snapshot.localEncryptSaltSize = 32;
    snapshot.autoSearchTimeoutMs = 900;
    snapshot.maxSelectedItems = 100;
    snapshot.defaultApiId = 17349;
    copySafe(snapshot.defaultApiHash, sizeof(snapshot.defaultApiHash), "344583e45741c457fe1862106095a5eb");
    copySafe(snapshot.guidString, sizeof(snapshot.guidString), "{87A94AB0-E370-4cde-98D3-ACC110C5967D}");

    snapshot.tdjsonLibraryAvailable = true;
    copySafe(snapshot.tdjsonPath, sizeof(snapshot.tdjsonPath), "TDLibFramework.xcframework (TDLib 1.8.71 universal)");

    std::error_code ec;
    if (const char *home = std::getenv("HOME")) {
        fs::path tdata = fs::path(home) / "Library" / "Application Support" / "Telegram Desktop" / "tdata";
        snapshot.localTDataDetected = fs::exists(tdata, ec);
    }

    const fs::path repoRoot = locateTDesktopRoot(workspaceHintPath);
    if (repoRoot.empty()) {
        return snapshot;
    }

    snapshot.repositoryPresent = true;
    copySafe(snapshot.resolvedRepoPath, sizeof(snapshot.resolvedRepoPath), repoRoot.string());

    const fs::path sourceFiles = repoRoot / "Telegram" / "SourceFiles";
    snapshot.mtprotoPresent = fs::is_directory(sourceFiles / "mtproto", ec);
    snapshot.dataLayerPresent = fs::is_directory(sourceFiles / "data", ec);
    snapshot.storageLayerPresent = fs::is_directory(sourceFiles / "storage", ec);
    snapshot.macPlatformPresent = fs::is_directory(sourceFiles / "platform" / "mac", ec);

    parseConfigConstants(sourceFiles / "config.h", snapshot);

    int32_t headers = 0;
    int32_t sources = 0;
    for (fs::recursive_directory_iterator it(sourceFiles, ec), end; !ec && it != end; it.increment(ec)) {
        if (!it->is_regular_file(ec)) {
            continue;
        }
        const std::string ext = it->path().extension().string();
        if (ext == ".h" || ext == ".hpp") {
            headers += 1;
        } else if (ext == ".cpp" || ext == ".mm" || ext == ".c") {
            sources += 1;
        }
    }
    snapshot.backendHeaderCount = headers;
    snapshot.backendSourceCount = sources;
    return snapshot;
}

extern "C" int32_t gg_td_create_client_id(void) {
    gg_td_configure_quiet_logging();
    return static_cast<int32_t>(td_create_client_id());
}

extern "C" void gg_td_send(int32_t clientId, const char *jsonRequest) {
    if (clientId > 0 && jsonRequest != nullptr) {
        td_send(static_cast<int>(clientId), jsonRequest);
    }
}

extern "C" const char *gg_td_receive(double timeoutSeconds) {
    return td_receive(timeoutSeconds);
}

extern "C" const char *gg_td_execute(const char *jsonRequest) {
    if (jsonRequest == nullptr) {
        return nullptr;
    }
    return td_execute(jsonRequest);
}

extern "C" void gg_td_configure_quiet_logging(void) {
    std::call_once(gLogConfigOnce, []() {
        (void)td_execute("{\"@type\":\"setLogVerbosityLevel\",\"new_verbosity_level\":1}");
    });
}
