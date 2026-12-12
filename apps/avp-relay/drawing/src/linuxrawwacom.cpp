// SPDX-License-Identifier: GPL-3.0-or-later
// Derived from the PLANK Client worker. See vendor/plank-client/VENDOR.md.
#include "linuxrawwacom.h"
#include "wacom_preflight.hpp"

#include <plank.h>
#include <libudev.h>

#include <algorithm>
#include <array>
#include <cerrno>
#include <chrono>
#include <cstdlib>
#include <cstring>
#include <endian.h>
#include <fcntl.h>
#include <linux/hidraw.h>
#include <linux/input.h>
#include <linux/uhid.h>
#include <poll.h>
#include <atomic>
#include <system_error>
#include <sys/eventfd.h>
#include <type_traits>
#include <utility>
#include <sys/ioctl.h>
#include <unistd.h>

namespace {

const unsigned int kWacomVendorId = 0x056a;
std::atomic<std::uint32_t> s_NextGeneration(0);

std::uint16_t nextGeneration()
{
    std::uint16_t generation;
    do {
        generation = static_cast<std::uint16_t>(
            s_NextGeneration.fetch_add(1, std::memory_order_relaxed) + 1);
    } while (generation == 0);
    return generation;
}

unsigned long getReportIoctl(std::uint8_t type, std::size_t size)
{
    switch (type) {
    case UHID_FEATURE_REPORT:
        return HIDIOCGFEATURE(size);
    case UHID_OUTPUT_REPORT:
        return HIDIOCGOUTPUT(size);
    case UHID_INPUT_REPORT:
        return HIDIOCGINPUT(size);
    default:
        return 0;
    }
}

unsigned long setReportIoctl(std::uint8_t type, std::size_t size)
{
    switch (type) {
    case UHID_FEATURE_REPORT:
        return HIDIOCSFEATURE(size);
    case UHID_OUTPUT_REPORT:
        return HIDIOCSOUTPUT(size);
    case UHID_INPUT_REPORT:
        return HIDIOCSINPUT(size);
    default:
        return 0;
    }
}

template<typename T>
T littleEndian(T value)
{
    static_assert(std::is_integral<T>::value, "integer wire fields only");
    if constexpr (sizeof(T) == 2) {
        std::uint16_t bits;
        std::memcpy(&bits, &value, sizeof(bits));
        bits = htole16(bits);
        std::memcpy(&value, &bits, sizeof(bits));
    }
    else if constexpr (sizeof(T) == 4) {
        std::uint32_t bits;
        std::memcpy(&bits, &value, sizeof(bits));
        bits = htole32(bits);
        std::memcpy(&value, &bits, sizeof(bits));
    }
    else {
        static_assert(sizeof(T) == 2 || sizeof(T) == 4,
                      "unsupported wire integer size");
    }
    return value;
}

template<typename T>
T readLittle(const T& source)
{
    T wire;
    std::memcpy(&wire, &source, sizeof(wire));
    return littleEndian(wire);
}

template<typename T>
void writeLittle(T& destination, T value)
{
    value = littleEndian(value);
    std::memcpy(&destination, &value, sizeof(value));
}

} // namespace

LinuxRawWacomInput::LinuxRawWacomInput(SendFrame sendFrame, Log log,
                                       GenerationProvider generationProvider)
    : m_WakeFd(eventfd(0, EFD_CLOEXEC | EFD_NONBLOCK)),
      m_Generation(0),
      m_InputSequence(0),
      m_AttachPending(false),
      m_Attached(false),
      m_SendFrame(std::move(sendFrame)),
      m_Log(std::move(log)),
      m_GenerationProvider(std::move(generationProvider))
{
    if (m_WakeFd < 0) throw std::system_error(errno, std::generic_category(), "Wacom eventfd");
    try {
        m_Thread = std::thread(&LinuxRawWacomInput::run, this);
    } catch (...) {
        close(m_WakeFd);
        throw;
    }
}

LinuxRawWacomInput::~LinuxRawWacomInput()
{
    {
        std::lock_guard<std::mutex> lock(m_Mutex);
        m_Stopping = true;
        wake();
    }
    m_Thread.join();
    close(m_WakeFd);
}

void LinuxRawWacomInput::wake()
{
    // An already signaled eventfd coalesces changes. The flags under m_Mutex
    // are authoritative when poll returns.
    while (eventfd_write(m_WakeFd, 1) < 0 && errno == EINTR) {}
}

void LinuxRawWacomInput::log(LogLevel level, const std::string& message) const
{
    if (m_Log) {
        m_Log(level, message);
    }
}

void LinuxRawWacomInput::setActive(bool active)
{
    std::lock_guard<std::mutex> lock(m_Mutex);
    if (m_Active == active) return;
    m_Active = active;
    if (!active) suspendForwarding();
    m_RetryAt = {};
    wake();
}

void LinuxRawWacomInput::beginReconnect()
{
    std::lock_guard<std::mutex> lock(m_Mutex);
    m_Reconnecting = true;
    suspendForwarding();
    wake();
}

void LinuxRawWacomInput::finishReconnect()
{
    std::lock_guard<std::mutex> lock(m_Mutex);
    if (!m_Reconnecting) return;
    m_Reconnecting = false;
    m_RetryAt = {};
    wake();
}

void LinuxRawWacomInput::run()
{
    using namespace std::chrono;
    std::array<pollfd, 1 + PLANK_RAW_HID_MAX_INTERFACES> fds{};
    fds[0] = {m_WakeFd, POLLIN, 0};
    std::unique_lock<std::mutex> lock(m_Mutex);
    while (!m_Stopping) {
        int timeout = -1;
        nfds_t count = 1;
        if (m_Active && !m_Reconnecting) {
            const auto now = steady_clock::now();
            if (m_AttachPending && now >= m_AttachDeadline) {
                log(LogLevel::Warning, "Wacom attachment timed out, retrying");
                suspendForwarding();
                m_RetryAt = now + seconds(1);
            }
            if (m_Interfaces.empty() && now >= m_RetryAt && (!discover() || !sendAttach())) {
                release();
                m_RetryAt = steady_clock::now() + seconds(1);
            }
            if (m_Attached) {
                for (const auto &interface : m_Interfaces)
                    fds[count++] = {interface.fd, POLLIN, 0};
            } else {
                const auto deadline = m_AttachPending ? m_AttachDeadline : m_RetryAt;
                timeout = static_cast<int>(std::max<int64_t>(0, ceil<milliseconds>(
                    deadline - steady_clock::now()).count()));
            }
        }

        // No periodic sleep between reports. Control changes wake the same
        // wait, including during a retry, a pending attach or an idle session.
        lock.unlock();
        const int ready = poll(fds.data(), count, timeout);
        const int error = errno;
        lock.lock();
        if (m_Stopping) break;
        if (ready < 0) {
            if (error == EINTR) continue;
            suspendForwarding();
            m_RetryAt = steady_clock::now() + seconds(1);
            continue;
        }
        if (fds[0].revents) {
            eventfd_t value;
            while (eventfd_read(m_WakeFd, &value) < 0 && errno == EINTR) {}
            continue;
        }
        // A control operation may have closed the descriptors between poll
        // and reacquiring the lock. Only this thread opens replacements.
        if (!m_Attached || count != m_Interfaces.size() + 1) continue;
        for (nfds_t i = 1; i < count; ++i) {
            const auto events = fds[i].revents;
            if ((events & (POLLHUP | POLLERR | POLLNVAL)) ||
                ((events & POLLIN) && !drainReports(static_cast<std::uint16_t>(i - 1)))) {
                suspendForwarding();
                break;
            }
        }
    }
    release();
}

bool LinuxRawWacomInput::discover()
{
    udev* context = udev_new();
    if (context == nullptr) {
        return false;
    }

    std::vector<std::pair<std::string, std::string> > candidates;
    udev_enumerate* enumerate = udev_enumerate_new(context);
    if (!enumerate || udev_enumerate_add_match_subsystem(enumerate, "hidraw") != 0 ||
            udev_enumerate_scan_devices(enumerate) != 0) {
        if (enumerate) udev_enumerate_unref(enumerate);
        udev_unref(context);
        return false;
    }
    udev_list_entry* devices = udev_enumerate_get_list_entry(enumerate);
    udev_list_entry* entry = nullptr;
    udev_list_entry_foreach(entry, devices) {
        udev_device* device = udev_device_new_from_syspath(
            context, udev_list_entry_get_name(entry));
        const char* node = device != nullptr ? udev_device_get_devnode(device) : nullptr;
        const auto physical = pltr_physical_wacom(device);
        if (node != nullptr && !physical.path.empty())
            candidates.emplace_back(physical.path, node);
        if (device != nullptr) {
            udev_device_unref(device);
        }
    }
    udev_enumerate_unref(enumerate);

    if (candidates.empty()) {
        udev_unref(context);
        return false;
    }
    std::sort(candidates.begin(), candidates.end());
    const std::string selectedParent = candidates.front().first;
    const std::size_t selectedCount = static_cast<std::size_t>(std::count_if(
        candidates.begin(), candidates.end(),
        [&selectedParent](const std::pair<std::string, std::string>& candidate) {
            return candidate.first == selectedParent;
        }));
    if (selectedCount == 0 || selectedCount > PLANK_RAW_HID_MAX_INTERFACES ||
            selectedCount != candidates.size()) {
        // Never silently capture one of several local Wacom tablets.
        udev_unref(context);
        return false;
    }

    hidraw_devinfo expectedInfo = {};
    for (const auto& candidate : candidates) {
        if (candidate.first != selectedParent) {
            continue;
        }
        const int fd = open(candidate.second.c_str(),
                            O_RDWR | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW);
        if (fd < 0) {
            udev_unref(context);
            return false;
        }
        hidraw_devinfo info = {};
        if (ioctl(fd, HIDIOCGRAWINFO, &info) < 0 ||
                info.vendor != kWacomVendorId ||
                (selectedParent.rfind("bluetooth:", 0) == 0 &&
                 info.bustype != BUS_BLUETOOTH) ||
                (m_Interfaces.empty() ? false :
                 info.bustype != expectedInfo.bustype ||
                 info.vendor != expectedInfo.vendor ||
                 info.product != expectedInfo.product)) {
            close(fd);
            udev_unref(context);
            return false;
        }
        if (m_Interfaces.empty()) {
            expectedInfo = info;
        }
        int descriptorSize = 0;
        if (ioctl(fd, HIDIOCGRDESCSIZE, &descriptorSize) < 0 ||
                descriptorSize <= 0 ||
                descriptorSize > static_cast<int>(PLANK_RAW_HID_MAX_DESCRIPTOR_SIZE)) {
            close(fd);
            udev_unref(context);
            return false;
        }
        hidraw_report_descriptor descriptor = {};
        descriptor.size = descriptorSize;
        if (ioctl(fd, HIDIOCGRDESC, &descriptor) < 0) {
            close(fd);
            udev_unref(context);
            return false;
        }
        HidInterface interface;
        interface.fd = fd;
        interface.descriptor.assign(descriptor.value,
                                    descriptor.value + descriptor.size);
        m_Interfaces.push_back(std::move(interface));
    }

    enumerate = udev_enumerate_new(context);
    if (!enumerate || udev_enumerate_add_match_subsystem(enumerate, "input") != 0 ||
            udev_enumerate_scan_devices(enumerate) != 0) {
        if (enumerate) udev_enumerate_unref(enumerate);
        udev_unref(context);
        return false;
    }
    devices = udev_enumerate_get_list_entry(enumerate);
    udev_list_entry_foreach(entry, devices) {
        udev_device* device = udev_device_new_from_syspath(
            context, udev_list_entry_get_name(entry));
        const char* node = device != nullptr ? udev_device_get_devnode(device) : nullptr;
        if (device != nullptr && node != nullptr &&
                pltr_physical_wacom(device).path == selectedParent &&
                std::strncmp(node, "/dev/input/event", 16) == 0) {
            const int fd = open(node, O_RDONLY | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW);
            if (fd < 0) {
                udev_device_unref(device);
                udev_enumerate_unref(enumerate);
                udev_unref(context);
                return false;
            }
            m_EventFds.push_back(fd);
        }
        if (device != nullptr) {
            udev_device_unref(device);
        }
    }
    udev_enumerate_unref(enumerate);
    udev_unref(context);

    return !m_Interfaces.empty() && !m_EventFds.empty();
}

bool LinuxRawWacomInput::sendAttach()
{
    PLANK_RAW_HID_DEVICE_MESSAGE device = {};
    device.interfaceCount = littleEndian(
        static_cast<std::uint16_t>(m_Interfaces.size()));

    hidraw_devinfo info = {};
    if (ioctl(m_Interfaces.front().fd, HIDIOCGRAWINFO, &info) < 0) {
        return false;
    }
    device.bus = littleEndian(static_cast<std::uint16_t>(info.bustype));
    device.vendor = littleEndian(static_cast<std::uint32_t>(info.vendor));
    device.product = littleEndian(static_cast<std::uint32_t>(info.product));

    std::array<char, 128> name = {};
    std::array<char, 64> physical = {};
    std::array<char, 64> unique = {};
    ioctl(m_Interfaces.front().fd, HIDIOCGRAWNAME(name.size()), name.data());
    ioctl(m_Interfaces.front().fd, HIDIOCGRAWPHYS(physical.size()), physical.data());
    ioctl(m_Interfaces.front().fd, HIDIOCGRAWUNIQ(unique.size()), unique.data());
    std::memcpy(device.name, name.data(), sizeof(device.name));
    std::memcpy(device.physical, physical.data(), sizeof(device.physical));
    std::memcpy(device.unique, unique.data(), sizeof(device.unique));

    input_id inputIdentity = {};
    if (!m_EventFds.empty() &&
            ioctl(m_EventFds.front(), EVIOCGID, &inputIdentity) == 0) {
        device.version = littleEndian(
            static_cast<std::uint32_t>(inputIdentity.version));
    }

    m_Generation = m_GenerationProvider ? m_GenerationProvider() : nextGeneration();
    if (m_Generation == 0) {
        log(LogLevel::Warning, "Unable to reserve Wacom attachment generation");
        return false;
    }
    m_InputSequence = 0;
    if (!sendFrame(PLANK_RAW_HID_DEVICE, 0, 0,
                   reinterpret_cast<const unsigned char*>(&device),
                   sizeof(device))) {
        return false;
    }
    for (std::size_t index = 0; index < m_Interfaces.size(); ++index) {
        const std::vector<unsigned char>& descriptor = m_Interfaces[index].descriptor;
        if (!sendFrame(PLANK_RAW_HID_DESCRIPTOR,
                       static_cast<std::uint16_t>(index), 0,
                       descriptor.data(), descriptor.size())) {
            return false;
        }
    }
    m_AttachPending = true;
    m_AttachDeadline = std::chrono::steady_clock::now() +
            std::chrono::seconds(3);
    log(LogLevel::Info,
        "Sent exact Wacom attach: " + std::to_string(m_Interfaces.size()) +
        " interfaces, generation " + std::to_string(m_Generation));
    return true;
}

bool LinuxRawWacomInput::sendFrame(std::uint16_t type,
                                   std::uint16_t interfaceId,
                                   std::uint32_t transactionId,
                                   const unsigned char* payload,
                                   std::size_t payloadLength)
{
    if (payloadLength > PLANK_RAW_HID_MAX_PAYLOAD_SIZE ||
            (payloadLength != 0 && payload == nullptr)) {
        return false;
    }
    std::array<unsigned char, sizeof(PLANK_RAW_HID_WIRE_HEADER) + PLANK_RAW_HID_MAX_PAYLOAD_SIZE> frame;
    PLANK_RAW_HID_WIRE_HEADER header = {};
    writeLittle(header.magic, static_cast<std::uint32_t>(PLANK_RAW_HID_WIRE_MAGIC));
    writeLittle(header.version, static_cast<std::uint16_t>(PLANK_RAW_HID_WIRE_VERSION));
    writeLittle(header.type, type);
    writeLittle(header.interfaceId, interfaceId);
    writeLittle(header.generation, m_Generation);
    writeLittle(header.transactionId, transactionId);
    writeLittle(header.payloadLength, static_cast<std::uint32_t>(payloadLength));
    std::memcpy(frame.data(), &header, sizeof(header));
    if (payloadLength != 0) {
        std::memcpy(frame.data() + sizeof(header), payload, payloadLength);
    }
    return m_SendFrame && m_SendFrame(frame.data(), sizeof(header) + payloadLength);
}

bool LinuxRawWacomInput::drainReports(std::uint16_t interfaceId)
{
    std::array<unsigned char, PLANK_RAW_HID_MAX_REPORT_SIZE> report;
    // Bound a busy interface so a second one and control replies get a turn.
    for (unsigned i = 0; i < 32; ++i) {
        const auto bytes = read(m_Interfaces[interfaceId].fd, report.data(), report.size());
        if (bytes < 0 && errno == EINTR) continue;
        if (bytes < 0 && (errno == EAGAIN || errno == EWOULDBLOCK)) return true;
        if (bytes <= 0 || !sendFrame(PLANK_RAW_HID_INPUT, interfaceId, ++m_InputSequence,
                                    report.data(), static_cast<std::size_t>(bytes))) return false;
    }
    return true;
}

void LinuxRawWacomInput::handleControl(const unsigned char* data,
                                       unsigned int length)
{
    if (data == nullptr || length < sizeof(PLANK_RAW_HID_WIRE_HEADER)) {
        return;
    }
    PLANK_RAW_HID_WIRE_HEADER header;
    std::memcpy(&header, data, sizeof(header));
    const std::uint32_t payloadLength = readLittle(header.payloadLength);
    if (readLittle(header.magic) != PLANK_RAW_HID_WIRE_MAGIC ||
            readLittle(header.version) != PLANK_RAW_HID_WIRE_VERSION ||
            payloadLength > PLANK_RAW_HID_MAX_PAYLOAD_SIZE ||
            length != sizeof(header) + payloadLength) {
        return;
    }

    const std::uint16_t type = readLittle(header.type);
    const std::uint16_t interfaceId = readLittle(header.interfaceId);
    const std::uint16_t generation = readLittle(header.generation);
    const std::uint32_t transactionId = readLittle(header.transactionId);
    const unsigned char* payload = data + sizeof(header);

    std::lock_guard<std::mutex> lock(m_Mutex);
    if (generation != m_Generation || m_Interfaces.empty()) {
        return;
    }
    if (type == PLANK_RAW_HID_ATTACH_RESULT && payloadLength == sizeof(std::int32_t)) {
        if (!m_AttachPending) return;
        std::int32_t result;
        std::memcpy(&result, payload, sizeof(result));
        result = littleEndian(result);
        m_AttachPending = false;
        if (result == 0 && setGrabbed(true)) {
            m_Attached = true;
            log(LogLevel::Info, "Exact Wacom device attached to host");
        }
        else {
            log(LogLevel::Warning, result == 0 ?
                "Unable to claim all Wacom event nodes after host attach" :
                std::string("Host rejected exact Wacom attach: ") + std::strerror(result));
            if (result == 0) {
                sendFrame(PLANK_RAW_HID_SUSPEND, 0, 0, nullptr, 0);
            }
            release();
            m_RetryAt = std::chrono::steady_clock::now() + std::chrono::seconds(1);
        }
        wake();
    }
    else if (type == PLANK_RAW_HID_GET_REPORT) {
        handleGetReport(interfaceId, transactionId, payload, payloadLength);
    }
    else if (type == PLANK_RAW_HID_SET_REPORT || type == PLANK_RAW_HID_OUTPUT) {
        handleSetReport(type, interfaceId, transactionId, payload, payloadLength);
    }
}

void LinuxRawWacomInput::handleGetReport(std::uint16_t interfaceId,
                                         std::uint32_t transactionId,
                                         const unsigned char* payload,
                                         std::size_t payloadLength)
{
    if (interfaceId >= m_Interfaces.size() || payloadLength != 2) {
        return;
    }
    std::array<unsigned char, PLANK_RAW_HID_MAX_REPORT_SIZE> report = {};
    report[0] = payload[0];
    const unsigned long request = getReportIoctl(payload[1], report.size());
    errno = 0;
    const int result = request != 0 ?
        ioctl(m_Interfaces[interfaceId].fd, request, report.data()) : -1;
    const std::int32_t error = result < 0 ? (request == 0 ? EINVAL : errno) : 0;
    const std::int32_t littleError = littleEndian(error);
    std::vector<unsigned char> reply(sizeof(littleError) + std::max(result, 0));
    std::memcpy(reply.data(), &littleError, sizeof(littleError));
    if (result > 0) {
        std::memcpy(reply.data() + sizeof(littleError), report.data(), result);
    }
    sendFrame(PLANK_RAW_HID_GET_REPORT_REPLY, interfaceId, transactionId,
              reply.data(), reply.size());
}

void LinuxRawWacomInput::handleSetReport(std::uint16_t type,
                                         std::uint16_t interfaceId,
                                         std::uint32_t transactionId,
                                         const unsigned char* payload,
                                         std::size_t payloadLength)
{
    if (interfaceId >= m_Interfaces.size() || payloadLength < 2) {
        return;
    }
    const unsigned long request = setReportIoctl(payload[0], payloadLength - 1);
    errno = 0;
    const int result = request != 0 ?
        ioctl(m_Interfaces[interfaceId].fd, request,
              const_cast<unsigned char*>(payload + 1)) : -1;
    if (type == PLANK_RAW_HID_SET_REPORT) {
        const std::int32_t error = result < 0 ?
            (request == 0 ? EINVAL : errno) : 0;
        const std::int32_t littleError = littleEndian(error);
        sendFrame(PLANK_RAW_HID_SET_REPORT_REPLY, interfaceId, transactionId,
                  reinterpret_cast<const unsigned char*>(&littleError),
                  sizeof(littleError));
    }
}

bool LinuxRawWacomInput::ownsTablet()
{
    std::lock_guard<std::mutex> lock(m_Mutex);
    return m_Attached && !m_EventFds.empty();
}

bool LinuxRawWacomInput::setGrabbed(bool grabbed)
{
    const int value = grabbed ? 1 : 0;
    bool success = true;
    for (int fd : m_EventFds) {
        if (ioctl(fd, EVIOCGRAB, value) < 0 && (grabbed || errno != ENODEV)) {
            log(LogLevel::Warning,
                std::string("Unable to ") + (grabbed ? "grab" : "release") +
                " Wacom event node: " + std::strerror(errno));
            success = false;
        }
    }
    if (grabbed && !success) {
        for (int fd : m_EventFds) ioctl(fd, EVIOCGRAB, 0);
    }
    return success;
}

void LinuxRawWacomInput::suspendForwarding()
{
    if (m_AttachPending || m_Attached) {
        if (sendFrame(PLANK_RAW_HID_SUSPEND, 0, 0, nullptr, 0)) {
            log(LogLevel::Info,
                "Suspended exact Wacom forwarding while preserving host endpoints");
        }
        else {
            log(LogLevel::Warning,
                "Unable to suspend exact Wacom forwarding cleanly");
        }
    }
    release();
}

void LinuxRawWacomInput::release()
{
    if (m_Attached) {
        setGrabbed(false);
    }
    for (int fd : m_EventFds) {
        close(fd);
    }
    for (const HidInterface& interface : m_Interfaces) {
        close(interface.fd);
    }
    m_EventFds.clear();
    m_Interfaces.clear();
    m_AttachPending = false;
    m_Attached = false;
}
