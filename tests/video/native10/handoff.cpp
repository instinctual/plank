/** @file Verify capture handoff, event synchronization and packet ownership without a GPU. */
#include "src/capture_display.h"
#include "src/thread_safe.h"

#include <atomic>
#include <cassert>
#include <chrono>
#include <future>
#include <iostream>
#include <memory>
#include <thread>
#include <vector>

using namespace std::chrono_literals;

int main() {
  video::capture_display_t<int> slot;
  assert(slot.withdrawn() && !slot.acquire_for(1ms));
  auto display = std::make_shared<int>(1);
  std::promise<void> waiting;
  auto encoder = std::async(std::launch::async, [&] {
    waiting.set_value();
    return slot.acquire_for(5s);
  });
  waiting.get_future().wait();
  assert(encoder.wait_for(10ms) == std::future_status::timeout);
  slot.publish(display);
  assert(encoder.wait_for(1s) == std::future_status::ready);
  auto held = encoder.get();
  assert(held == display && !slot.withdrawn());
  slot.withdraw();
  assert(!slot.acquire_for(1ms) && slot.withdrawn());
  display = std::make_shared<int>(2);
  slot.publish(display);
  assert(*held == 1 && slot.acquire_for(0ms) == display);
  display.reset();
  assert(slot.withdrawn() && !slot.acquire_for(1ms));

  // Exercise concurrent reads of both the optional value and the stop flag.
  safe::event_t<int> event;
  std::atomic_bool begin {false};
  std::thread producer([&] {
    while (!begin.load()) std::this_thread::yield();
    for (int i = 0; i < 20000; ++i) {
      event.raise(i);
      event.stop();
      event.reset();
    }
    event.raise(42);
  });
  begin = true;
  for (int i = 0; i < 20000; ++i) {
    (void) event.peek();
    (void) event.running();
  }
  producer.join();
  assert(event.peek() && event.running() && event.try_pop() == 42);
  assert(!event.try_pop());

  safe::queue_t<std::vector<int>> packets {2};
  std::vector<int> first {1}, second {2};
  auto *payload = first.data();
  packets.raise(std::move(first));
  packets.raise(std::move(second));
  assert(!packets.raise_reliable({3}, 1ms));
  auto received = packets.try_pop();
  assert(received && received->data() == payload);
  assert(packets.raise_reliable({3}, 0ms));
  assert(packets.pop()->front() == 2 && packets.pop(0ms)->front() == 3);
  assert(!packets.try_pop() && !packets.pop(1ms));
  packets.raise(std::vector<int> {4});
  packets.stop();
  assert(!packets.try_pop() && !packets.pop() && !packets.pop(0ms));
  std::cout << "Capture display handoff, event lifetime and packet ownership passed\n";
}
