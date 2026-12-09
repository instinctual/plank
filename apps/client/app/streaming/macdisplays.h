#pragma once

#include <QRect>
#include <QSize>

// Read-only CoreGraphics/AppKit display snapshots. Qt owns the session windows.
namespace MacDisplays {
bool currentModeForBounds(const QRect& bounds, QSize& pixels, QRect& matchedBounds, bool fullscreen);
}
