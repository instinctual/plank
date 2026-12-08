/**
 * @file tests/unit/test_plank_bitrate.cpp
 * @brief Tests PLANK active-session bitrate payload validation.
 */

#include "src/plank_bitrate.h"

#include "../tests_common.h"

TEST(PlankBitrate, ValidatesExactStartupTarget) {
  EXPECT_EQ(plank::bitrate::validate_target(100000), 100000);
  EXPECT_EQ(plank::bitrate::validate_target(
              plank::bitrate::minimum_kbps),
            plank::bitrate::minimum_kbps);
  EXPECT_EQ(plank::bitrate::validate_target(
              plank::bitrate::maximum_kbps),
            plank::bitrate::maximum_kbps);
  EXPECT_FALSE(plank::bitrate::validate_target(0).has_value());
  EXPECT_FALSE(plank::bitrate::validate_target(500001).has_value());
}

TEST(PlankBitrate, SeparatesEncoderTargetFromTransportLimits) {
  const auto normal = plank::bitrate::transport_for(75000, 150);
  EXPECT_EQ(normal.target_kbps, 75000);
  EXPECT_EQ(normal.peak_kbps, 112500);
  const auto minimum = plank::bitrate::transport_for(500, 100);
  EXPECT_EQ(minimum.target_kbps, 10000);
  EXPECT_EQ(minimum.peak_kbps, 10000);
  const auto maximum = plank::bitrate::transport_for(500000, 400);
  EXPECT_EQ(maximum.target_kbps, 500000);
  EXPECT_EQ(maximum.peak_kbps, 1000000);
}
