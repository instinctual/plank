// SPDX-License-Identifier: GPL-3.0-or-later
#include "../../shared/Bridge/PlankVisionMeter.h"
#include <cassert>
#include <cmath>
#include <cstdio>

int main() {
    constexpr uint64_t second = 1000000000;
    auto *meter = plank_vision_meter_create(0, 11);
    auto rates = plank_vision_meter_sample(meter, second, 6025000, 60, 70, 10000, 12, 0);
    assert(std::abs(rates.mbps - 48.2) < 0.001);
    assert(rates.decoded_fps == 60 && rates.rendered_fps == 59);
    assert(std::abs(rates.loss_before - 0.12) < 0.001 && rates.loss_after == 0);
    rates = plank_vision_meter_sample(meter, 3 * second, 8025000, 178, 186, 20000, 19, 1);
    assert(rates.mbps == 8 && rates.decoded_fps == 59 && rates.rendered_fps == 58);
    assert(std::abs(rates.loss_before - 0.12) < 0.001 && std::abs(rates.loss_after - 0.01) < 0.001);
    for (uint64_t t = 4; t <= 13; ++t) {
        rates = plank_vision_meter_sample(meter, t * second, 8025000, 178, 186, 20000, 19, 1);
        assert(rates.mbps == 0 && rates.rendered_fps == 0);
        if (t == 10) assert(std::abs(rates.loss_before - 0.12) < 0.001);
        if (t == 11) assert(std::abs(rates.loss_before - 0.07) < 0.001);
    }
    assert(rates.loss_before < 0 && rates.loss_after < 0);
    rates = plank_vision_meter_sample(meter, 14 * second, 9000000, 238, 246, 21000, 20, 2);
    assert(std::abs(rates.loss_after - 0.1) < 0.001);
    rates = plank_vision_meter_sample(meter, 25 * second, 9500000, 239, 247, 22000, 21, 3);
    assert(rates.mbps < 0 && rates.loss_before < 0 && rates.loss_after < 0);
    rates = plank_vision_meter_sample(meter, 26 * second, 1, 1, 1, 10, 0, 0);
    assert(rates.decoded_fps < 0 && rates.loss_before < 0);
    rates = plank_vision_meter_sample(meter, 27 * second, 500001, 61, 61, 30, 0, 0);
    assert(rates.mbps == 4 && rates.rendered_fps == 60 && rates.loss_before == 0 && rates.loss_after == 0);
    rates = plank_vision_meter_sample(meter, 28 * second, 1000001, 121, 61, 40, 0, 0);
    assert(rates.decoded_fps == 60 && rates.rendered_fps == 0);
    plank_vision_meter_destroy(meter);
    puts("Vision toolbar throughput, rendering, timing, FEC peaks, reset and idle checks passed.");
}
