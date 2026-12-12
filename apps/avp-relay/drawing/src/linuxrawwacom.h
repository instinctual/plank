// SPDX-License-Identifier: GPL-3.0-or-later
// Derived from the PLANK Client worker. See vendor/plank-client/VENDOR.md.
#pragma once

#include <chrono>
#include <cstddef>
#include <cstdint>
#include <functional>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

class LinuxRawWacomInput
{
public:
    enum class LogLevel { Info, Warning };
    using SendFrame = std::function<bool(const unsigned char*, std::size_t)>;
    using Log = std::function<void(LogLevel, const std::string&)>;
    using GenerationProvider = std::function<std::uint16_t()>;

    LinuxRawWacomInput(SendFrame sendFrame, Log log, GenerationProvider generationProvider = {});
    ~LinuxRawWacomInput();

    LinuxRawWacomInput(const LinuxRawWacomInput&) = delete;
    LinuxRawWacomInput& operator=(const LinuxRawWacomInput&) = delete;

    void setActive(bool active);
    void beginReconnect();
    void finishReconnect();
    void handleControl(const unsigned char* data, unsigned int length);
    bool ownsTablet();

private:
    struct HidInterface {
        int fd;
        std::vector<unsigned char> descriptor;
    };

    void run();
    bool discover();
    bool sendAttach();
    bool sendFrame(std::uint16_t type, std::uint16_t interfaceId,
                   std::uint32_t transactionId,
                   const unsigned char* payload, std::size_t payloadLength);
    friend struct WacomReaderFixture;
    void wake();
    bool drainReports(std::uint16_t interfaceId);
    void handleGetReport(std::uint16_t interfaceId, std::uint32_t transactionId,
                         const unsigned char* payload, std::size_t payloadLength);
    void handleSetReport(std::uint16_t type, std::uint16_t interfaceId,
                         std::uint32_t transactionId,
                         const unsigned char* payload, std::size_t payloadLength);
    bool setGrabbed(bool grabbed);
    void suspendForwarding();
    void release();
    void log(LogLevel level, const std::string& message) const;

    bool m_Active = false;
    bool m_Stopping = false;
    bool m_Reconnecting = false;
    int m_WakeFd;
    std::thread m_Thread;
    std::mutex m_Mutex;
    std::chrono::steady_clock::time_point m_RetryAt{};
    std::vector<HidInterface> m_Interfaces;
    std::vector<int> m_EventFds;
    std::uint16_t m_Generation;
    std::uint32_t m_InputSequence;
    bool m_AttachPending;
    bool m_Attached;
    SendFrame m_SendFrame;
    Log m_Log;
    GenerationProvider m_GenerationProvider;
    std::chrono::steady_clock::time_point m_AttachDeadline;
};
