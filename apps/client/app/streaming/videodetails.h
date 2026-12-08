#pragma once

#include "../../../../protocol/plank-transport/include/plank_video_details.h"
#include <QCoreApplication>
#include <QVariantMap>

namespace PlankVideoInfo {
// Called only for a validated, negotiated Host snapshot.
inline QVariantMap fields(const PlankVideoDetails& d)
{
    const auto tr = [](const char* text) { return QCoreApplication::translate("VideoDetails", text); };
    const auto& p = plank_encoding_profiles[d.profile];
    const char* sources[] = {"", "NvFBC", "Mutter GPU", "XShm", "ScreenCaptureKit"};
    const char* stages[] = {"Unknown", "Sign-in screen", "Desktop"};
    const char* reasons[] = {"", "NvFBC unavailable at sign-in", "Compositor capture unavailable",
                            "Compositor frame could not be verified"};
    const char* passes[] = {"", "Single-pass", "Quarter-resolution two-pass", "Full-resolution two-pass"};
    const QString format = QStringLiteral("%1 %2-bit %3 · %4 · %5")
        .arg(strcmp(p.codec, "h264") == 0 ? QStringLiteral("H.264") : QStringLiteral("HEVC"))
        .arg(p.bit_depth).arg(QString::fromLatin1(p.chroma), d.full_range ? tr("Full range") : tr("Limited range"),
              p.rgb_identity ? tr("RGB identity") : QString::fromLatin1(p.matrix).toUpper());
    QVariantMap map {
        {"stage", tr(stages[d.stage])},
        {"source", QStringLiteral("%1 · %2-bit").arg(tr(sources[d.source])).arg(d.source == PLANK_VIDEO_NVFBC ? 8 : 10)},
        {"stream", QStringLiteral("%1 × %2 · %3 fps").arg(d.width).arg(d.height).arg(d.fps_x100 / 100.0, 0, 'g', 5)},
        {"format", format},
        {"encoder", p.encoder == PLANK_ENCODER_NVENC ? QStringLiteral("NVIDIA NVENC") :
                    p.encoder == PLANK_ENCODER_APPLE ? QStringLiteral("Apple VideoToolbox") : QStringLiteral("x264")},
        {"target", QStringLiteral("%1 Mbps").arg(d.target_kbps / 1000.0, 0, 'g', 5)}
    };
    if (d.fallback) map.insert("fallback", tr(reasons[d.fallback]));
    if (d.preset) map.insert("preset", p.encoder == PLANK_ENCODER_X264 ?
        QString::fromLatin1(plank_video_x264_presets[d.preset]) : QStringLiteral("P%1").arg(d.preset));
    if (d.pass) map.insert("passes", tr(passes[d.pass]));
    if (d.vbv_bits) map.insert("vbv", tr("%1 frames").arg(double(d.vbv_bits) * d.fps_x100 / (double(d.target_kbps) * 100000), 0, 'g', 3));
    if (d.lookahead) map.insert("lookahead", d.lookahead == PLANK_SWITCH_ON ? tr("On") : tr("Off"));
    if (d.b_frames != PLANK_B_FRAMES_UNKNOWN) map.insert("bFrames", QString::number(d.b_frames));
    return map;
}
}
