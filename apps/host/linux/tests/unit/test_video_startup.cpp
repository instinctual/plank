/**
 * @file tests/unit/test_video_startup.cpp
 * @brief Delayed video qualification and session responses during Linux Host startup.
 */
#include "src/session/video_request_status.h"
#include "src/video_startup.h"

#include <chrono>
#include <gtest/gtest.h>
#include <latch>
#include <sstream>
#include <thread>
#include <vector>

using namespace std::chrono_literals;

namespace {
  TEST(VideoStartup, HealthyWorkerProbesOnceAndNeverWaits) {
    video::startup_readiness_t startup;
    int probes = 0;
    auto probe = [&] { ++probes; return true; };
    startup.try_probe(probe);
    startup.recover(probe, [](auto) { ADD_FAILURE() << "healthy worker waited"; return true; });
    startup.try_probe(probe);
    EXPECT_TRUE(startup.ready());
    EXPECT_EQ(probes, 1);
  }

  TEST(VideoStartup, LateCaptureAndFailedEncoderAreBothProbedAgain) {
    video::startup_readiness_t startup;
    int capture_probes = 0;
    int encoder_probes = 0;
    auto probe = [&] { return ++capture_probes >= 2 && ++encoder_probes >= 2; };
    std::vector<std::chrono::seconds> delays;
    startup.try_probe(probe);
    EXPECT_FALSE(startup.ready());
    startup.recover(probe, [&](auto delay) {
      EXPECT_FALSE(startup.ready());
      delays.push_back(delay);
      return delays.size() > 4;
    });
    EXPECT_EQ(delays, (std::vector {1s, 2s}));
    EXPECT_EQ(capture_probes, 3);
    EXPECT_EQ(encoder_probes, 2);
    EXPECT_TRUE(startup.ready());
  }

  TEST(VideoStartup, ColdBootStillProbesAnOnDemandDriverAfterTheFirstInterval) {
    video::startup_readiness_t startup;
    int probes = 0;
    auto probe = [&] { ++probes; return true; };
    int waits = 0;
    startup.recover(probe, [&](auto delay) {
      EXPECT_EQ(probes, 0);
      EXPECT_EQ(delay, 1s);
      return ++waits > 1;
    });
    EXPECT_EQ(probes, 1);
    EXPECT_EQ(waits, 1);
    EXPECT_TRUE(startup.ready());
  }

  TEST(VideoStartup, PersistentFailureBacksOffAndShutdownCancelsNextProbe) {
    video::startup_readiness_t startup;
    int probes = 0;
    auto probe = [&] { ++probes; return false; };
    std::vector<std::chrono::seconds> delays;
    startup.try_probe(probe);
    startup.recover(probe, [&](auto delay) {
      delays.push_back(delay);
      return delays.size() == 8;
    });
    EXPECT_EQ(delays, (std::vector {1s, 2s, 4s, 8s, 16s, 30s, 30s, 30s}));
    EXPECT_EQ(probes, 8);
    EXPECT_FALSE(startup.ready());
  }

  TEST(VideoStartup, RequestsDuringAProbeCannotObservePartialCapabilities) {
    video::startup_readiness_t startup;
    std::latch started {1};
    std::latch finish {1};
    int profile_count = 0;
    auto probe = [&] {
      started.count_down();
      finish.wait();
      profile_count = 7;
      return true;
    };
    std::jthread worker {[&] { startup.try_probe(probe); }};
    started.wait();
    EXPECT_EQ(nvhttp::video_request_error(true, startup.ready()), &nvhttp::video_initializing);
    EXPECT_EQ(nvhttp::video_request_error(false, startup.ready()), &nvhttp::authentication_required);
    finish.count_down();
    while (!startup.ready()) {
      std::this_thread::yield();
    }
    EXPECT_EQ(profile_count, 7);
    EXPECT_EQ(nvhttp::video_request_error(true, startup.ready()), nullptr);
    EXPECT_EQ(nvhttp::video_request_error(false, startup.ready()), &nvhttp::authentication_required);
  }

  TEST(VideoStartup, ExistingSessionEnvelopeCarriesTheRetryReason) {
    for (const auto *error : {&nvhttp::authentication_required, &nvhttp::video_initializing, &nvhttp::display_unavailable}) {
      for (const auto *path : {"/plank/topology", "/applist", "/launch", "/resume"}) {
        std::istringstream body {error->xml(path)};
        boost::property_tree::ptree parsed;
        boost::property_tree::read_xml(body, parsed);
        EXPECT_EQ(parsed.get<unsigned int>("root.<xmlattr>.status_code"), error->code);
        EXPECT_EQ(parsed.get<std::string>("root.<xmlattr>.status_message"), error->message);
        EXPECT_EQ(parsed.get<std::string>("root.<xmlattr>.query"), path);
      }
    }
    EXPECT_EQ(nvhttp::authentication_required.code, 401u);
    EXPECT_EQ(nvhttp::video_initializing.code, 503u);
    EXPECT_EQ(nvhttp::display_unavailable.code, 503u);
  }
}  // namespace
