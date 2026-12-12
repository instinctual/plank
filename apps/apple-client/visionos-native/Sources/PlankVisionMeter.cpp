// SPDX-License-Identifier: GPL-3.0-or-later
#include "../../shared/Bridge/PlankVisionMeter.h"
#include "../../../client/app/streaming/videopacketlosswindow.h"

// Reuse the desktop Client's intervals and independent ten-second FEC peaks.
struct PlankVisionMeter {
    uint64_t time, bytes, decoded, presented;
    VideoPacketLossInterval interval;
    VideoPacketLossPeakWindow before, after;
};

PlankVisionMeter *plank_vision_meter_create(uint64_t now, uint64_t presented) {
    auto *meter = new PlankVisionMeter{now, 0, 0, presented, {}, {}, {}};
    meter->interval.addCumulative(0, 0, 0);
    return meter;
}

void plank_vision_meter_destroy(PlankVisionMeter *meter) {
    delete meter;
}

PlankVisionRates plank_vision_meter_sample(PlankVisionMeter *m, uint64_t now,
    uint64_t bytes, uint64_t decoded, uint64_t presented,
    uint64_t symbols, uint64_t missing, uint64_t unrecovered) {
    PlankVisionRates rates{-1, -1, -1, -1, -1};
    if (!m || now <= m->time) return rates;
    const auto nanos = now - m->time;
    // A long suspension is not a meaningful one-second rate sample.
    if (nanos <= 3000000000ULL && bytes >= m->bytes && decoded >= m->decoded && presented >= m->presented) {
        const double perSecond = 1e9 / static_cast<double>(nanos);
        rates.mbps = (bytes - m->bytes) * perSecond * 8e-6;
        rates.decoded_fps = (decoded - m->decoded) * perSecond;
        rates.presented_fps = (presented - m->presented) * perSecond;
        const auto loss = m->interval.addCumulative(symbols, missing, unrecovered);
        // An idle interval ages previous samples without inventing a zero.
        rates.loss_before = m->before.addSample(now / 1000000, loss ? loss->before : -1.0f);
        rates.loss_after = m->after.addSample(now / 1000000, loss ? loss->after : -1.0f);
    } else {
        m->before.reset();
        m->after.reset();
        m->interval.reset();
        m->interval.addCumulative(symbols, missing, unrecovered);
    }
    m->time = now;
    m->bytes = bytes;
    m->decoded = decoded;
    m->presented = presented;
    return rates;
}
