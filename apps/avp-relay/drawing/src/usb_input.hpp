// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "protocol.h"

#include <chrono>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

// The drawing worker never opens a keyboard or mouse. The management service
// owns device permissions and authenticates this socket's Unix peer.
class PltrUsbInput {
public:
    ~PltrUsbInput() { disconnect(); }
    void select(std::uint8_t mask) {
        disconnect();
        // Include the Wacom route so Setup can yield its preview lease.
        wanted_ = mask & (PLTR_DEVICE_WACOM | PLTR_DEVICE_KEYBOARD | PLTR_DEVICE_MOUSE);
        retry_ = {};
    }
    int fd() const { return fd_; }
    void refresh(const std::uint8_t client[32]) {
        if (!wanted_ || fd_ >= 0 || Clock::now() < retry_) return;
        retry_ = Clock::now() + std::chrono::seconds(1);
        sockaddr_un address{};
        address.sun_family = AF_UNIX;
        static constexpr char name[] = "plank-relay-usb-input-v1";
        std::memcpy(address.sun_path + 1, name, sizeof(name)-1);
        const int sock = socket(AF_UNIX, SOCK_SEQPACKET | SOCK_NONBLOCK | SOCK_CLOEXEC, 0);
        if (sock < 0) return;
        ucred peer{};
        socklen_t size = sizeof(peer);
        std::uint8_t request[33] = {wanted_};
        std::memcpy(request + 1, client, 32);
        if (connect(sock, reinterpret_cast<sockaddr *>(&address),
                    offsetof(sockaddr_un, sun_path) + sizeof(name)) != 0 ||
            getsockopt(sock, SOL_SOCKET, SO_PEERCRED, &peer, &size) != 0 ||
            size != sizeof(peer) || peer.uid != 0 ||
            send(sock, request, sizeof(request), MSG_NOSIGNAL) != sizeof(request)) {
            close(sock);
            return;
        }
        fd_ = sock;
    }
    // A broken local stream always resets the remote pressed state.
    bool next(std::uint8_t (&data)[PLTR_INPUT_SIZE]) {
        if (fd_ < 0) return false;
        auto n = recv(fd_, data, sizeof(data), MSG_DONTWAIT | MSG_TRUNC);
        if (n < 0 && (errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR)) return false;
        // A tablet-only route is a lease notification, never a USB stream.
        if (!(wanted_ & (PLTR_DEVICE_KEYBOARD | PLTR_DEVICE_MOUSE))) {
            disconnect();
            return false;
        }
        if (n != sizeof(data) || (data[0] && !(wanted_ & data[0] & (PLTR_DEVICE_KEYBOARD | PLTR_DEVICE_MOUSE)))) {
            disconnect();
            std::memset(data, 0, sizeof(data));
        }
        return true;
    }
private:
    using Clock = std::chrono::steady_clock;
    Clock::time_point retry_{};
    int fd_ = -1;
    std::uint8_t wanted_ = 0;
    void disconnect() { if (fd_ >= 0) close(fd_); fd_ = -1; }
};
