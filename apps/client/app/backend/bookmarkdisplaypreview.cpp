#include "bookmarkdisplaypreview.h"
#include "../streaming/plankdisplaymode.h"
#include "../streaming/plankpresentation.h"
#include <QCoreApplication>

namespace {
QSize hostDesktop(const QVariantMap& request, const QVector<NvClientDisplay>& displays,
                  QVariantList& outputs, QString& notice)
{
    const int layout = request.value("layout").toInt();
    const bool mac = request.value("macHost").toBool();
    QStringList modes;
    QString kind;
    if (layout == 0) {
        if (mac) {
            const QSize size = NvOutputTopology::macDisplayModeSize(
                NvOutputTopology::resolveMacClientDisplayMode(displays, &notice));
            if (!size.isEmpty()) outputs.append(QRect(QPoint(), size));
            return size;
        }
        if (!NvOutputTopology::resolveClientDisplayLayout(displays, kind, modes, &notice)) return {};
    } else if (layout == 1 && !mac) {
        const auto saved = request.value("physical").toMap();
        outputs = saved.value("rects").toList();
        notice = outputs.isEmpty() ? QCoreApplication::translate("BookmarkDisplayPreview", "Host layout available after connecting.") :
                                    QCoreApplication::translate("BookmarkDisplayPreview", "Last known Host layout");
        return saved.value("size").toSize();
    } else {
        kind = (layout == 3 && !mac) ? NvOutputTopology::DualHorizontalHostLayout : NvOutputTopology::SingleHostLayout;
        const auto choices = NvOutputTopology::qualifiedVirtualModes();
        modes.append(choices.value(request.value("leftModeIndex", -1).toInt()));
        if (kind == NvOutputTopology::DualHorizontalHostLayout)
            modes.append(choices.value(request.value("rightModeIndex", -1).toInt()));
    }
    const QSize canvas = NvOutputTopology::virtualCanvasSize(kind, modes);
    if (canvas.isEmpty()) {
        notice = QCoreApplication::translate("BookmarkDisplayPreview", "Choose a supported combination of display resolutions.");
        return {};
    }
    int x = 0;
    for (const auto& mode : modes) {
        const auto size = NvOutputTopology::virtualModeSize(mode);
        outputs.append(QRect(QPoint(x, 0), size));
        x += size.width();
    }
    return canvas;
}

QRect windowViewport(const BookmarkDisplayPreview::Monitor& monitor, QSize host)
{
    const QSize logical = PlankDisplayMode::initialWindowSize(monitor.workArea.size(), host);
    const QPointF origin = QPointF(monitor.workArea.topLeft()) +
        QPointF(monitor.workArea.width() - logical.width(), monitor.workArea.height() - logical.height()) / 2;
    return QRect((origin * monitor.pixelRatio).toPoint(), logical * monitor.pixelRatio);
}
}

QVariantMap BookmarkDisplayPreview::describe(const QVariantMap& request, const QVector<Monitor>& monitors,
                                            const QString& selectionNotice)
{
    QVector<NvClientDisplay> modes;
    QSize combined(0, 0);
    QSize target;
    for (const auto& monitor : monitors) {
        modes.append(monitor.mode);
        const auto size = monitor.mode.nativeSize;
        combined.rwidth() += size.width();
        combined.setHeight(qMax(combined.height(), size.height()));
        if (monitor.mode.primary) target = size;
    }
    QVariantList hostRects;
    QString hostNotice;
    const QSize host = hostDesktop(request, modes, hostRects, hostNotice);
    QVariantMap result{{"hostSize", host}, {"hostRects", hostRects}, {"hostNotice", hostNotice},
                       {"clientNotice", selectionNotice}};
    if (target.isEmpty()) return result;

    const QSize streamTarget = PlankDisplayMode::useCombinedClientSize(monitors.size() == 2, hostRects.size()) ?
        combined : target;
    const bool keepHostPixels = request.value("native").toBool() || request.value("macHost").toBool();
    const QSize stream = (host.isEmpty() || keepHostPixels) ? host : PlankDisplayMode::resolve(streamTarget, host);
    const QRect content = PlankPresentation::videoRect(host, stream);
    if (!content.isEmpty()) {
        // Round endpoints rather than widths so adjacent outputs meet at fractional scales.
        const auto encodedPoint = [&](int x, int y) {
            return content.topLeft() + QPoint(qRound(qreal(x) * content.width() / host.width()),
                                              qRound(qreal(y) * content.height() / host.height()));
        };
        QVariantList encodedRects;
        for (const auto& value : hostRects) {
            const QRect r = value.toRect();
            const auto start = encodedPoint(r.x(), r.y());
            const auto end = encodedPoint(r.x() + r.width(), r.y() + r.height());
            encodedRects.append(QRect(start, QSize(end.x() - start.x(), end.y() - start.y())));
        }
        result.insert("streamRects", encodedRects);
        result.insert("hostToStreamScale", qreal(content.width()) / host.width());
    }
    const bool windowed = request.value("windowed").toBool();
    QSize view = windowed ? QSize() : combined;
    QVariantList screens;
    QSize panels(0, 0);
    int x = 0;
    for (const auto& monitor : monitors) {
        const auto size = monitor.mode.nativeSize;
        const QRect panel(QPoint(panels.width(), 0), monitor.panel);
        panels.rwidth() += panel.width();
        panels.setHeight(qMax(panels.height(), panel.height()));
        QVariantMap screen{{"bounds", panel}};
        if (!stream.isEmpty() && (!windowed || monitor.mode.primary)) {
            // Fullscreen excludes any top inset already reserved by macOS.
            const QRect viewport = windowed ? windowViewport(monitor, host) :
                QRect(QPoint(0, monitor.panel.height() - size.height()), size);
            const QRect output = windowed ? QRect(QPoint(), viewport.size()) : QRect(QPoint(x, 0), size);
            const auto slice = PlankPresentation::sliceForDrawable(stream, windowed ? viewport.size() : combined,
                                                                  output, viewport.size());
            screen.insert("viewport", viewport);
            if (windowed) view = viewport.size();
            if (slice.visible) {
                // Place the encoded stream in viewport coordinates. Each screen
                // clips that stream to the same slice as the live renderer.
                const auto& src = slice.sourceRect;
                const auto& dst = slice.destinationRect;
                const qreal sx = dst.width() / src.width(), sy = dst.height() / src.height();
                screen.insert("picture", QRectF(dst.x() - src.x() * sx, dst.y() - src.y() * sy,
                                                stream.width() * sx, stream.height() * sy));
            }
        }
        screens.append(screen);
        x += size.width();
    }
    result.insert("streamSize", stream);
    result.insert("viewSize", view);
    if (!stream.isEmpty() && !view.isEmpty()) {
        const QRect displayed = PlankPresentation::videoRect(stream, view);
        result.insert("streamToViewScale", qreal(displayed.width()) / stream.width());
    }
    result.insert("clientSize", panels);
    result.insert("screens", screens);
    return result;
}
