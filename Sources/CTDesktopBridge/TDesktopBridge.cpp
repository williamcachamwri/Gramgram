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

