#include "bluetooth_drawing_server.hpp"
#include <cassert>
#include <chrono>
#include <thread>
int main() {
    using Server = PltrBluetoothDrawingServer;
    using Stream = Server::Stream;
    const std::string name = "plank-ble-bridge-test-" + std::to_string(getpid());
    auto connect_peer = [&](const std::string &n) {
        int fd = socket(AF_UNIX, SOCK_STREAM, 0); assert(fd >= 0);
        sockaddr_un a{}; a.sun_family = AF_UNIX;
        memcpy(a.sun_path + 1, n.data(), n.size());
        assert(connect(fd, reinterpret_cast<sockaddr *>(&a),
                       offsetof(sockaddr_un, sun_path) + 1 + n.size()) == 0);
        return fd;
    };
    PltrBluetoothDrawingServer production;
    // Tests never bind the production name; its production policy has no uid override.
    PltrBluetoothDrawingServer server({name, static_cast<std::uint32_t>(getuid())});
    assert(server.bind());
    PltrBluetoothDrawingServer collision({name, static_cast<std::uint32_t>(getuid())});
    assert(!collision.bind());
    int client = connect_peer(name), accepted = server.accept();
    assert(accepted >= 0);
    assert(Server::waitForStream(accepted, -1, 20) == Stream::unavailable);
    int stop[2];
    assert(pipe(stop) == 0);
    assert(write(stop[1], "s", 1) == 1);
    assert(Server::waitForStream(accepted, stop[0]) == Stream::unavailable);
    close(stop[0]); close(stop[1]);
    close(client);
    assert(Server::waitForStream(accepted, -1) == Stream::unavailable);
    close(accepted);

    for (const auto first : {std::uint8_t(PLTR_HEADER_SIZE + 1), std::uint8_t('P'), std::uint8_t(0xff)}) {
        client = connect_peer(name);
        accepted = server.accept();
        assert(accepted >= 0);
        std::thread producer([=] {
            std::this_thread::sleep_for(std::chrono::milliseconds(40));
            assert(write(client, &first, 1) == 1);
        });
        const auto expected = first == 'P' ? Stream::enrollment :
            first == 0xff ? Stream::unavailable : Stream::drawing;
        assert(Server::waitForStream(accepted, -1) == expected);
        producer.join();
        std::uint8_t peeked{};
        assert(read(accepted, &peeked, 1) == 1 && peeked == first);
        close(accepted); close(client);
    }
    PltrBluetoothDrawingServer denied({name + "-denied", static_cast<std::uint32_t>(getuid() + 1)});
    assert(denied.bind()); client = connect_peer(name + "-denied");
    assert(denied.accept() == -1 && errno == EACCES);
    char byte; assert(recv(client, &byte, 1, 0) == 0); close(client);
}
