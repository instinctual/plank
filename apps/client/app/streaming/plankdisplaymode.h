#pragma once

#include <QSize>

class PlankDisplayMode
{
public:
    static bool useCombinedClientSize(bool horizontalPair, int hostOutputs)
    {
#ifdef Q_OS_MACOS
        return horizontalPair && hostOutputs > 1;
#else
        Q_UNUSED(hostOutputs);
        return horizontalPair;
#endif
    }

    static QSize initialWindowSize(QSize available, QSize desktop)
    {
        if (available.isEmpty()) return {};
        const QSize bounds(qMax(1, qRound(available.width() * 0.8)),
                           qMax(1, qRound(available.height() * 0.8)));
        return desktop.isEmpty() ? bounds : desktop.scaled(bounds, Qt::KeepAspectRatio).expandedTo(QSize(1, 1));
    }

    static QSize qualifiedMaximum();

    static QSize resolve(const QSize& detectedResolution,
                         const QSize& hostCanvasResolution = QSize(),
                         const QSize& maximumResolution = qualifiedMaximum());

private:
    static QSize fitWithin(const QSize& requestedResolution,
                           const QSize& maximumResolution);
};
