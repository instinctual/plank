#include <QtTest>

#include "backend/bookmarkdisplaypreview.h"
#include "streaming/plankpresentation.h"
#include "streaming/qt/sessiongeometry.h"

class TestPlankPresentation : public QObject
{
    Q_OBJECT

private slots:
    void bookmarkPreviewShowsUnequalDisplaysAndStreamResolution();
    void bookmarkPreviewMapsUnequalOutputsThroughBothScalingStages();
    void bookmarkPreviewUsesTheSelectedWindowAndMonitorSeams();
    void bookmarkPreviewUsesKnownPhysicalAndMacLayouts();
    void exactDualOutputSlices();
    void fullFrameResize_data();
    void fullFrameResize();
    void fractionalSplitStaysWithinStream();
    void preservesAspectWithDifferentHostAndClientModes();
    void letterboxedDualOutputSlices();
    void mapsEachWindowIntoOneStreamCanvas();
    void preservesMappingWithScaledLogicalWindows();
    void mapsCursorIntoSingleOutput();
    void mapsCursorAcrossDualOutputSeam();
    void mapsCursorAcrossAsymmetricOutputSeam();
    void mapsMixedRetinaDrawable();
    void scalesLetterboxToBackingPixels();
    void rejectsInvisibleOrInvalidDrawables();
    void routesCapturedDragAcrossMixedDpiOutputs();
    void routesCapturedDragAtExactSeam();
    void retainsCapturedDragOutsidePresentation();
    void rejectsInvalidPointerSource();
};


void TestPlankPresentation::exactDualOutputSlices()
{
    const QSize size(5120, 2160);
    const auto left = PlankPresentation::sliceForOutput(
                size, size, QRect(0, 0, 2560, 2160));
    const auto right = PlankPresentation::sliceForOutput(
                size, size, QRect(2560, 0, 2560, 2160));

    QVERIFY(left.visible);
    QCOMPARE(left.sourceRect, QRectF(0, 0, 2560, 2160));
    QCOMPARE(left.destinationRect, QRect(0, 0, 2560, 2160));
    QVERIFY(right.visible);
    QCOMPARE(right.sourceRect, QRectF(2560, 0, 2560, 2160));
    QCOMPARE(right.destinationRect, QRect(0, 0, 2560, 2160));
}

void TestPlankPresentation::fullFrameResize_data()
{
    QTest::addColumn<QSize>("drawable");
    QTest::newRow("reported-black-window") << QSize(2557, 1430);
    QTest::newRow("one-pixel-shorter") << QSize(2557, 1429);
    QTest::newRow("one-pixel-taller") << QSize(2557, 1431);
    QTest::newRow("restored-window") << QSize(2570, 1436);
    QTest::newRow("width-rounded-up") << QSize(2450, 1500);
    QTest::newRow("width-rounded-down") << QSize(2459, 1500);
}

void TestPlankPresentation::fullFrameResize()
{
    QFETCH(QSize, drawable);
    const QSize stream(2560, 1440);
    const auto slice = PlankPresentation::sliceForDrawable(
                stream, drawable, QRect(QPoint(), drawable), drawable);
    const QtSessionGeometry geometry{stream, slice.sourceRect, slice.destinationRect, drawable, drawable};
    QVERIFY(slice.visible);
    QVERIFY(geometry.valid());
    // The renderer checks strict bounds. A fuzzy rectangle comparison would
    // also accept a source edge one floating-point step outside the frame.
    QVERIFY(slice.sourceRect.contains(QRectF(QPointF(), stream)));
}

void TestPlankPresentation::fractionalSplitStaysWithinStream()
{
    const QSize stream(5120, 2160);
    const QSize canvas(2553, 1436);
    const int split = 1920;
    const QRect leftOutput(0, 0, split, canvas.height());
    const QRect rightOutput(split, 0, canvas.width() - split, canvas.height());
    const auto left = PlankPresentation::sliceForDrawable(stream, canvas, leftOutput, leftOutput.size());
    const auto right = PlankPresentation::sliceForDrawable(stream, canvas, rightOutput, rightOutput.size());
    const QRectF bounds(QPointF(), stream);
    QVERIFY(left.visible && right.visible);
    QVERIFY(bounds.contains(left.sourceRect));
    QVERIFY(bounds.contains(right.sourceRect));
    QVERIFY(left.sourceRect.right() == right.sourceRect.left());
    QCOMPARE(right.sourceRect.left(), qreal(split) * stream.width() / canvas.width());
    QVERIFY(right.sourceRect.right() == stream.width());
}

void TestPlankPresentation::preservesAspectWithDifferentHostAndClientModes()
{
    // Two 1920x1080 Host outputs on taller client monitors. Retain the client
    // pixel canvas: substituting Host output sizes would stretch each image
    // vertically to 2160 instead of preserving its aspect and letterboxing.
    const QSize stream(3840, 1080);
    const QSize canvas(5120, 2160);
    const QSize drawable(2560, 2160);
    for (int index = 0; index < 2; ++index) {
        const QRect output(index * drawable.width(), 0, drawable.width(), drawable.height());
        const auto slice = PlankPresentation::sliceForDrawable(stream, canvas, output, drawable);
        QCOMPARE(slice.sourceRect, QRectF(index * 1920, 0, 1920, 1080));
        QCOMPARE(slice.destinationRect, QRect(0, 360, 2560, 1440));
        // Mouse/pen and cursor mappings share the same geometry, including a
        // Retina window's logical coordinates and noninteractive black bars.
        for (int scale : {1, 2}) {
            const QSize window = drawable / scale;
            const QPointF center(window.width() / 2.0, window.height() / 2.0);
            QPointF streamPoint, windowPoint;
            QVERIFY(PlankPresentation::mapWindowPointToStream(
                center, window, stream, canvas, output, streamPoint, false));
            QCOMPARE(streamPoint, QPointF(index * 1920 + 960, 540));
            QVERIFY(PlankPresentation::mapStreamPointToWindow(
                streamPoint, stream, canvas, output, window, windowPoint));
            QCOMPARE(windowPoint, center);
            QVERIFY(!PlankPresentation::mapWindowPointToStream(
                QPointF(center.x(), 0), window, stream, canvas, output, streamPoint, false));
        }
    }
}

void TestPlankPresentation::letterboxedDualOutputSlices()
{
    const QSize stream(3840, 2160);
    const QSize canvas(5120, 2160);
    QCOMPARE(PlankPresentation::videoRect(stream, canvas),
             QRect(640, 0, 3840, 2160));

    const auto left = PlankPresentation::sliceForOutput(
                stream, canvas, QRect(0, 0, 2560, 2160));
    const auto right = PlankPresentation::sliceForOutput(
                stream, canvas, QRect(2560, 0, 2560, 2160));
    QCOMPARE(left.sourceRect, QRectF(0, 0, 1920, 2160));
    QCOMPARE(left.destinationRect, QRect(640, 0, 1920, 2160));
    QCOMPARE(right.sourceRect, QRectF(1920, 0, 1920, 2160));
    QCOMPARE(right.destinationRect, QRect(0, 0, 1920, 2160));
}

void TestPlankPresentation::mapsEachWindowIntoOneStreamCanvas()
{
    QPointF point;
    QVERIFY(PlankPresentation::mapWindowPointToStream(
                QPointF(1280, 1080), QSize(2560, 2160),
                QSize(5120, 2160), QSize(5120, 2160),
                QRect(0, 0, 2560, 2160), point, false));
    QCOMPARE(point, QPointF(1280, 1080));

    QVERIFY(PlankPresentation::mapWindowPointToStream(
                QPointF(0, 1080), QSize(2560, 2160),
                QSize(5120, 2160), QSize(5120, 2160),
                QRect(2560, 0, 2560, 2160), point, false));
    QCOMPARE(point, QPointF(2560, 1080));
}

void TestPlankPresentation::preservesMappingWithScaledLogicalWindows()
{
    QPointF point;
    QVERIFY(PlankPresentation::mapWindowPointToStream(
                QPointF(1024, 864), QSize(2048, 1728),
                QSize(5120, 2160), QSize(5120, 2160),
                QRect(2560, 0, 2560, 2160), point, false));
    QCOMPARE(point, QPointF(3840, 1080));

    QPointF windowPoint;
    QVERIFY(PlankPresentation::mapStreamPointToWindow(
                point, QSize(5120, 2160), QSize(5120, 2160),
                QRect(2560, 0, 2560, 2160), QSize(2048, 1728),
                windowPoint));
    QCOMPARE(windowPoint, QPointF(1024, 864));
}

void TestPlankPresentation::mapsCursorIntoSingleOutput()
{
    QPointF windowPoint;
    QVERIFY(PlankPresentation::mapStreamPointToWindow(
                QPointF(960, 540), QSize(1920, 1080), QSize(1920, 1080),
                QRect(0, 0, 1920, 1080), QSize(1920, 1080), windowPoint));
    QCOMPARE(windowPoint, QPointF(960, 540));
}

void TestPlankPresentation::mapsCursorAcrossDualOutputSeam()
{
    const QSize canvas(5120, 2160);
    QPointF windowPoint;

    QVERIFY(PlankPresentation::mapStreamPointToWindow(
                QPointF(2559, 1080), canvas, canvas,
                QRect(0, 0, 2560, 2160), QSize(2560, 2160), windowPoint));
    QCOMPARE(windowPoint, QPointF(2559, 1080));
    QVERIFY(!PlankPresentation::mapStreamPointToWindow(
                QPointF(2560, 1080), canvas, canvas,
                QRect(0, 0, 2560, 2160), QSize(2560, 2160), windowPoint));

    QVERIFY(PlankPresentation::mapStreamPointToWindow(
                QPointF(2560, 1080), canvas, canvas,
                QRect(2560, 0, 2560, 2160), QSize(2560, 2160), windowPoint));
    QCOMPARE(windowPoint, QPointF(0, 1080));
}

void TestPlankPresentation::mapsCursorAcrossAsymmetricOutputSeam()
{
    const QSize canvas(5120, 2160);
    QPointF windowPoint;

    QVERIFY(PlankPresentation::mapStreamPointToWindow(
                QPointF(3839, 1080), canvas, canvas,
                QRect(0, 0, 3840, 2160), QSize(3840, 2160), windowPoint));
    QCOMPARE(windowPoint, QPointF(3839, 1080));
    QVERIFY(!PlankPresentation::mapStreamPointToWindow(
                QPointF(3840, 1080), canvas, canvas,
                QRect(0, 0, 3840, 2160), QSize(3840, 2160), windowPoint));

    QVERIFY(PlankPresentation::mapStreamPointToWindow(
                QPointF(3840, 1080), canvas, canvas,
                QRect(3840, 0, 1280, 2160), QSize(1280, 2160), windowPoint));
    QCOMPARE(windowPoint, QPointF(0, 1080));
    QVERIFY(PlankPresentation::mapStreamPointToWindow(
                QPointF(5119, 1080), canvas, canvas,
                QRect(3840, 0, 1280, 2160), QSize(1280, 2160), windowPoint));
    QCOMPARE(windowPoint, QPointF(1279, 1080));
}

void TestPlankPresentation::mapsMixedRetinaDrawable()
{
    const QSize canvas(6016, 2234);
    const QRect laptop(2560, 0, 3456, 2234);
    const auto slice = PlankPresentation::sliceForDrawable(canvas, canvas, laptop,
                                                          QSize(3456, 2234));
    QCOMPARE(slice.sourceRect, QRectF(laptop));
    QCOMPARE(slice.destinationRect, QRect(0, 0, 3456, 2234));
    QPointF streamPoint, windowPoint;
    QVERIFY(PlankPresentation::mapWindowPointToStream(
        QPointF(864, 558.5), QSize(1728, 1117), canvas, canvas, laptop,
        streamPoint, false));
    QCOMPARE(streamPoint, QPointF(4288, 1117));
    QVERIFY(PlankPresentation::mapStreamPointToWindow(streamPoint, canvas, canvas,
        laptop, QSize(1728, 1117), windowPoint));
    QCOMPARE(windowPoint, QPointF(864, 558.5));
}

void TestPlankPresentation::scalesLetterboxToBackingPixels()
{
    const auto slice = PlankPresentation::sliceForDrawable(
        QSize(3840, 2160), QSize(5120, 2160), QRect(0, 0, 2560, 2160),
        QSize(1280, 1080));
    QVERIFY(slice.visible);
    QCOMPARE(slice.sourceRect, QRectF(0, 0, 1920, 2160));
    QCOMPARE(slice.destinationRect, QRect(320, 0, 960, 1080));
    QPointF point;
    QVERIFY(!PlankPresentation::mapWindowPointToStream(
        QPointF(100, 500), QSize(1280, 1080), QSize(3840, 2160),
        QSize(5120, 2160), QRect(0, 0, 2560, 2160), point, false));
    QVERIFY(PlankPresentation::mapWindowPointToStream(
        QPointF(800, 540), QSize(1280, 1080), QSize(3840, 2160),
        QSize(5120, 2160), QRect(0, 0, 2560, 2160), point, false));
    QCOMPARE(point, QPointF(960, 1080));
}

void TestPlankPresentation::rejectsInvisibleOrInvalidDrawables()
{
    QVERIFY(!PlankPresentation::sliceForDrawable(QSize(1920, 2160),
        QSize(5120, 2160), QRect(0, 0, 1280, 2160), QSize(1280, 2160)).visible);
    QVERIFY(!PlankPresentation::sliceForDrawable(QSize(1920, 1080),
        QSize(1920, 1080), QRect(), QSize(1920, 1080)).visible);
    QVERIFY(!PlankPresentation::sliceForDrawable(QSize(1920, 1080),
        QSize(1920, 1080), QRect(0, 0, 1920, 1080), QSize(0, 0)).visible);
}

void TestPlankPresentation::routesCapturedDragAcrossMixedDpiOutputs()
{
    // The button remains captured by the originating window in both directions.
    // Logical desktop coordinates use the active Mac scaling, not panel pixels.
    const QVector<QRect> windows {QRect(-2056, 0, 2056, 1329),
                                 QRect(0, 0, 2560, 1440)};
    const QVector<QRect> canvasRects {QRect(0, 0, 3456, 2234),
                                     QRect(3456, 0, 2560, 1440)};
    const QSize canvas(6016, 2234);
    QPointF local, stream;
    int target = PlankPresentation::resolvePointerOutput(windows, 1,
                                                         QPointF(-1028, 664.5), local);
    QCOMPARE(target, 0);
    QCOMPARE(local, QPointF(1028, 664.5));
    QVERIFY(PlankPresentation::mapWindowPointToStream(local, windows[target].size(),
        canvas, canvas, canvasRects[target], stream, true));
    QCOMPARE(stream, QPointF(1728, 1117));

    target = PlankPresentation::resolvePointerOutput(windows, 0,
                                                      QPointF(3336, 720), local);
    QCOMPARE(target, 1);
    QCOMPARE(local, QPointF(1280, 720));
    QVERIFY(PlankPresentation::mapWindowPointToStream(local, windows[target].size(),
        canvas, canvas, canvasRects[target], stream, true));
    QCOMPARE(stream, QPointF(4736, 720));
}

void TestPlankPresentation::routesCapturedDragAtExactSeam()
{
    const QVector<QRect> windows {QRect(-1728, 40, 1728, 1117),
                                 QRect(0, 0, 2560, 1440)};
    QPointF local;
    QCOMPARE(PlankPresentation::resolvePointerOutput(windows, 0,
        QPointF(1728, 160), local), 1);
    QCOMPARE(local, QPointF(0, 200));
    QCOMPARE(PlankPresentation::resolvePointerOutput(windows, 1,
        QPointF(-0.5, 200), local), 0);
    QCOMPARE(local, QPointF(1727.5, 160));
}

void TestPlankPresentation::retainsCapturedDragOutsidePresentation()
{
    const QVector<QRect> windows {QRect(-1728, 0, 1728, 1117),
                                 QRect(0, 0, 2560, 1440)};
    QPointF local;
    // Below the shorter screen: preserve the existing clamping/release policy.
    QCOMPARE(PlankPresentation::resolvePointerOutput(windows, 1,
        QPointF(-100, 1200), local), 1);
    QCOMPARE(local, QPointF(-100, 1200));
    QCOMPARE(PlankPresentation::resolvePointerOutput(windows, 1,
        QPointF(100, 200), local), 1);
    QCOMPARE(local, QPointF(100, 200));
}

void TestPlankPresentation::rejectsInvalidPointerSource()
{
    QPointF local;
    QCOMPARE(PlankPresentation::resolvePointerOutput({}, 0, QPointF(), local), -1);
    QCOMPARE(PlankPresentation::resolvePointerOutput({QRect()}, 0, QPointF(), local), -1);
    QCOMPARE(PlankPresentation::resolvePointerOutput({QRect(0, 0, 100, 100)},
        1, QPointF(), local), -1);
}

namespace {
BookmarkDisplayPreview::Monitor monitor(QRect bounds, bool target, int scale = 1)
{
    const QSize pixels = bounds.size() * scale;
    return {{bounds, pixels, scale == 1 ? QSize() : pixels, target},
            pixels, QRect(QPoint(), bounds.size()), qreal(scale)};
}
}

void TestPlankPresentation::bookmarkPreviewShowsUnequalDisplaysAndStreamResolution()
{
    const QVector<BookmarkDisplayPreview::Monitor> screens{monitor({0, 0, 1920, 1080}, true)};
    const auto choices = NvOutputTopology::qualifiedVirtualModes();
    QVariantMap request{{"layout", 3}, {"leftModeIndex", choices.indexOf("3840x2160")},
                        {"rightModeIndex", choices.indexOf("1280x2160")}, {"native", true}};
    auto preview = BookmarkDisplayPreview::describe(request, screens);
    const QVariantList expected{QRect(0, 0, 3840, 2160), QRect(3840, 0, 1280, 2160)};
    QCOMPARE(preview.value("hostRects").toList(), expected);
    QCOMPARE(preview.value("streamSize").toSize(), QSize(5120, 2160));
    const QRectF image(0, 135, 1920, 810);
    QCOMPARE(preview.value("screens").toList().first().toMap().value("picture").toRectF(), image);
    request["native"] = false;
    preview = BookmarkDisplayPreview::describe(request, screens);
    QCOMPARE(preview.value("streamSize").toSize(), QSize(1920, 810));
    QCOMPARE(preview.value("screens").toList().first().toMap().value("picture").toRectF(), image);
    request["leftModeIndex"] = choices.indexOf("1920x1080");
    preview = BookmarkDisplayPreview::describe(request, screens);
    QCOMPARE(preview.value("hostSize").toSize(), QSize(3200, 2160));
    QCOMPARE(preview.value("hostRects").toList().at(1).toRect(), QRect(1920, 0, 1280, 2160));
    request["leftModeIndex"] = choices.indexOf("5120x2160");
    request["rightModeIndex"] = choices.indexOf("5120x2160");
    QVERIFY(BookmarkDisplayPreview::describe(request, screens).value("hostSize").toSize().isEmpty());
}

void TestPlankPresentation::bookmarkPreviewMapsUnequalOutputsThroughBothScalingStages()
{
    const QVector<BookmarkDisplayPreview::Monitor> screens{monitor({0, 0, 5120, 2160}, true)};
    const auto modes = NvOutputTopology::qualifiedVirtualModes();
    QVariantMap request{{"layout", 3}, {"leftModeIndex", modes.indexOf("5120x2160")},
                        {"rightModeIndex", modes.indexOf("2560x1440")}, {"native", true}};
    const QVariantList native{QRect(0, 0, 5120, 2160), QRect(5120, 0, 2560, 1440)};
    const QVariantList scaled{QRect(0, 0, 3413, 1440), QRect(3413, 0, 1707, 960)};
    const QRectF displayed(0, 360, 5120, 1440);
    auto preview = BookmarkDisplayPreview::describe(request, screens);
    QCOMPARE(preview.value("streamSize").toSize(), QSize(7680, 2160));
    QCOMPARE(preview.value("streamRects").toList(), native);
    QCOMPARE(preview.value("hostToStreamScale").toDouble(), 1.);
    QCOMPARE(preview.value("streamToViewScale").toDouble(), 2. / 3.);
    QCOMPARE(preview.value("screens").toList().first().toMap().value("picture").toRectF(), displayed);

    request["native"] = false;
    preview = BookmarkDisplayPreview::describe(request, screens);
    QCOMPARE(preview.value("streamSize").toSize(), QSize(5120, 1440));
    QCOMPARE(preview.value("streamRects").toList(), scaled);
    QCOMPARE(preview.value("hostToStreamScale").toDouble(), 2. / 3.);
    QCOMPARE(preview.value("streamToViewScale").toDouble(), 1.);
    QCOMPARE(preview.value("screens").toList().first().toMap().value("picture").toRectF(), displayed);
}

void TestPlankPresentation::bookmarkPreviewUsesTheSelectedWindowAndMonitorSeams()
{
    const QVector<BookmarkDisplayPreview::Monitor> screens{
        monitor({0, 0, 2560, 2160}, false), monitor({2560, 0, 2560, 2160}, true)};
    const auto choices = NvOutputTopology::qualifiedVirtualModes();
    QVariantMap request{{"layout", 3}, {"leftModeIndex", choices.indexOf("3840x2160")},
                        {"rightModeIndex", choices.indexOf("1280x2160")}, {"native", true}};
    const auto preview = BookmarkDisplayPreview::describe(request, screens);
    auto outputs = preview["screens"].toList();
    QCOMPARE(outputs.size(), 2);
    QCOMPARE(outputs[0].toMap().value("picture").toRectF(), QRectF(0, 0, 5120, 2160));
    QCOMPARE(outputs[1].toMap().value("picture").toRectF(), QRectF(-2560, 0, 5120, 2160));
    request["windowed"] = true;
    const auto windowed = BookmarkDisplayPreview::describe(request, screens);
    outputs = windowed["screens"].toList();
    QVERIFY(!outputs[0].toMap().contains("viewport"));
    QCOMPARE(outputs[1].toMap().value("viewport").toRect(), QRect(256, 648, 2048, 864));
    QCOMPARE(windowed["streamSize"], preview["streamSize"]);
}

void TestPlankPresentation::bookmarkPreviewUsesKnownPhysicalAndMacLayouts()
{
    const QVector<BookmarkDisplayPreview::Monitor> screens{
        monitor({0, 0, 1280, 1080}, true, 2), monitor({1280, 0, 1280, 1080}, false, 2)};
    QVariantMap request{{"layout", 0}, {"native", true}};
    QCOMPARE(BookmarkDisplayPreview::describe(request, screens)["hostRects"].toList().size(), 2);
    request["macHost"] = true;
    auto preview = BookmarkDisplayPreview::describe(request, screens);
    QCOMPARE(preview["hostRects"].toList(), QVariantList{QRect(0, 0, 5120, 2160)});
    request["layout"] = 1;
    request["leftModeIndex"] = NvOutputTopology::qualifiedVirtualModes().indexOf("5120x2160");
    request["native"] = false;
    QCOMPARE(BookmarkDisplayPreview::describe(request, {screens.first()})["streamSize"].toSize(), QSize(5120, 2160));
    request["macHost"] = false;
    preview = BookmarkDisplayPreview::describe(request, screens);
    QVERIFY(preview["hostRects"].toList().isEmpty());
    QVERIFY(!preview["hostNotice"].toString().isEmpty());
    const QVariantList physical{QRect(0, 120, 1920, 1080), QRect(1920, 0, 1920, 1200)};
    request["physical"] = QVariantMap{{"size", QSize(3840, 1200)}, {"rects", physical}};
    QCOMPARE(BookmarkDisplayPreview::describe(request, screens)["hostRects"].toList(), physical);
}

QTEST_APPLESS_MAIN(TestPlankPresentation)

#include "test_plankpresentation.moc"
