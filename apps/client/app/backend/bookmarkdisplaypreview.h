#pragma once

#include "outputtopology.h"
#include <QVariantMap>

namespace BookmarkDisplayPreview {
// The same matched display mode used at launch, plus local screen/work-area
// geometry for depicting the initial session window.
struct Monitor {
    NvClientDisplay mode;
    QSize panel;
    QRect workArea;
    qreal pixelRatio;
};

QVariantMap describe(const QVariantMap& request, const QVector<Monitor>& monitors,
                     const QString& selectionNotice = {});
}
