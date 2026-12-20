#include "arm64_mpv_options.h"
#include <mpv/client.h>
#include <chrono>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <memory>
#include <stdexcept>
#include <string>

static void check(int status, const char* operation) {
    if (status < 0) {
        throw std::runtime_error(std::string(operation) + ": " + mpv_error_string(status));
    }
}

static void play(const char* source) {
    std::unique_ptr<mpv_handle, decltype(&mpv_terminate_destroy)> player(mpv_create(), mpv_terminate_destroy);
    auto* handle = player.get();
    if (!handle) throw std::runtime_error("mpv_create failed");
    check(mpv_request_log_messages(handle, "debug"), "request playback log");
    check(mpv_set_option_string(handle, "config", "no"), "config");
    check(mpv_set_option_string(handle, "vo", "null"), "headless video");
    check(mpv_set_option_string(handle, "ao", "null"), "headless audio");
    for (const char* name : arm64MpvScriptOptions) {
        check(mpv_set_option_string(handle, name, "no"), name);
    }
    check(mpv_initialize(handle), "initialize player");
    const char* load[] = {"loadfile", source, nullptr};
    check(mpv_command(handle, load), "load video");

    bool loaded = false;
    bool sought = false;
    bool resumed = false;
    const auto deadline = std::chrono::steady_clock::now() + std::chrono::seconds(15);
    while (std::chrono::steady_clock::now() < deadline) {
        const mpv_event* event = mpv_wait_event(handle, 0.2);
        switch (event->event_id) {
            case MPV_EVENT_LOG_MESSAGE: {
                auto* message = static_cast<mpv_event_log_message*>(event->data);
                if (std::strstr(message->text, "Loading lua script")) {
                    throw std::runtime_error(message->text);
                }
                break;
            }
            case MPV_EVENT_FILE_LOADED:
                loaded = true;
                break;
            case MPV_EVENT_PLAYBACK_RESTART:
                if (!sought) {
                    const char* seek[] = {"seek", "0.5", "absolute+exact", nullptr};
                    check(mpv_command(handle, seek), "seek");
                    sought = true;
                } else {
                    resumed = true;
                }
                break;
            case MPV_EVENT_END_FILE: {
                auto* end = static_cast<mpv_event_end_file*>(event->data);
                if (!loaded || !resumed || end->reason != MPV_END_FILE_REASON_EOF)
                    throw std::runtime_error("Unexpected playback end");
                return;
            }
            case MPV_EVENT_QUEUE_OVERFLOW:
                throw std::runtime_error("Playback test lost events");
            default:
                break;
        }
    }
    throw std::runtime_error("Playback timed out");
}

int main() {
    const char* source = "arm64-playback.y4m";
    try {
        std::ofstream video(source, std::ios::binary);
        video << "YUV4MPEG2 W64 H48 F20:1 Ip A1:1 C420jpeg\n";
        for (int frame = 0; frame < 24; ++frame) {
            video << "FRAME\n" << std::string(64 * 48, 16 + frame * 8) << std::string(64 * 24, static_cast<char>(128));
        }
        video.close();
        if (!video) throw std::runtime_error("Cannot write playback fixture");
        for (int i = 0; i < 3; ++i) play(source);
        std::remove(source);
        std::puts("ARM64 mpv playback, seek, resume and teardown passed without Lua clients.");
        return 0;
    } catch (const std::exception& error) {
        std::remove(source);
        std::fprintf(stderr, "Playback test failed: %s\n", error.what());
        return 1;
    }
}
