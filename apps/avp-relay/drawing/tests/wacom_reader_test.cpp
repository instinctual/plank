// SPDX-License-Identifier: GPL-3.0-or-later
#include "linuxrawwacom.h"
#include <plank.h>

#include <cassert>
#include <condition_variable>
#include <cstring>
#include <endian.h>
#include <memory>
#include <sys/socket.h>
#include <unistd.h>

using namespace std::chrono_literals;

// Exercise the production reader with packet boundaries and disconnects, but
// no udev scan, real EVIOCGRAB, tablet, or Host. Only the test can install fds.
struct WacomReaderFixture {
    static void attach(LinuxRawWacomInput &reader, int fd, std::uint16_t generation,
                       bool waiting = false) {
        std::lock_guard<std::mutex> lock(reader.m_Mutex);
        assert(reader.m_Interfaces.empty());
        reader.m_Interfaces.push_back({fd, {}});
        reader.m_Generation = generation;
        reader.m_InputSequence = 0;
        reader.m_AttachPending = waiting;
        reader.m_AttachDeadline = std::chrono::steady_clock::now();
        reader.m_Attached = !waiting;
        reader.m_Active = true;
        // Do not attempt discovery after a simulated unplug.
        reader.m_RetryAt = std::chrono::steady_clock::now() + 1h;
        reader.wake();
    }
};

struct Reports {
    std::mutex mutex;
    std::condition_variable ready;
    std::vector<PLANK_RAW_HID_WIRE_HEADER> headers;
    bool failInput = false;

    bool receive(const unsigned char *bytes, std::size_t size) {
        std::lock_guard<std::mutex> lock(mutex);
        PLANK_RAW_HID_WIRE_HEADER header{};
        assert(size >= sizeof(header));
        std::memcpy(&header, bytes, sizeof(header));
        const auto type = le16toh(header.type);
        assert(type == PLANK_RAW_HID_INPUT || type == PLANK_RAW_HID_SUSPEND);
        if (type == PLANK_RAW_HID_INPUT) {
            assert(size == sizeof(header) + 1);
            assert(bytes[sizeof(header)] == le32toh(header.transactionId));
        } else {
            assert(size == sizeof(header));
        }
        headers.push_back(header);
        ready.notify_one();
        return !(failInput && type == PLANK_RAW_HID_INPUT);
    }

    void expect(std::size_t count, std::uint16_t generation, std::uint16_t type) {
        std::unique_lock<std::mutex> lock(mutex);
        assert(ready.wait_for(lock, 2s, [&] { return headers.size() >= count; }));
        assert(le16toh(headers.at(count - 1).generation) == generation);
        assert(le16toh(headers.at(count - 1).type) == type);
    }
};

int main() {
    Reports reports;
    auto reader = std::make_unique<LinuxRawWacomInput>(
        [&](const unsigned char *data, std::size_t size) { return reports.receive(data, size); },
        LinuxRawWacomInput::Log{});
    int pair[2];
    auto attach = [&](std::uint16_t generation, bool waiting = false) {
        assert(socketpair(AF_UNIX, SOCK_SEQPACKET | SOCK_NONBLOCK, 0, pair) == 0);
        WacomReaderFixture::attach(*reader, pair[1], generation, waiting);
    };
    attach(17);
    // More than two drain budgets. Sequence numbers and contents must match.
    for (unsigned char value = 1; value <= 80; ++value)
        assert(send(pair[0], &value, 1, MSG_NOSIGNAL) == 1);
    reports.expect(80, 17, PLANK_RAW_HID_INPUT);
    close(pair[0]);
    reports.expect(81, 17, PLANK_RAW_HID_SUSPEND);

    attach(18);
    unsigned char first = 1;
    assert(send(pair[0], &first, 1, MSG_NOSIGNAL) == 1);
    reports.expect(82, 18, PLANK_RAW_HID_INPUT);
    reader->beginReconnect();
    reports.expect(83, 18, PLANK_RAW_HID_SUSPEND);
    close(pair[0]);
    reader->setActive(false);
    reader->finishReconnect();
    attach(19);
    reader->setActive(false);
    reports.expect(84, 19, PLANK_RAW_HID_SUSPEND);
    close(pair[0]);

    reports.failInput = true;
    attach(20);
    assert(send(pair[0], &first, 1, MSG_NOSIGNAL) == 1);
    reports.expect(86, 20, PLANK_RAW_HID_SUSPEND);
    close(pair[0]);
    attach(21, true);
    reports.expect(87, 21, PLANK_RAW_HID_SUSPEND);
    // A one-second rediscovery backoff must be interruptible.
    auto before = std::chrono::steady_clock::now();
    reader.reset();
    assert(std::chrono::steady_clock::now() - before < 750ms);
    close(pair[0]);
    assert(reports.headers.size() == 87);
}
