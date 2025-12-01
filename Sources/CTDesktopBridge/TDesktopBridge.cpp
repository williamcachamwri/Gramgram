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
