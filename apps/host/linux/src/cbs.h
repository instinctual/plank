/**
 * @file src/cbs.h
 * @brief Inspect the color metadata in an encoded NVENC probe frame.
 */
#pragma once

#include <cstddef>
#include <cstdint>

namespace cbs {
  bool validate_sps(const std::uint8_t *data, std::size_t size, int codec_id);
}
