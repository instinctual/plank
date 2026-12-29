// SPDX-License-Identifier: GPL-3.0-or-later
// Loaded only by the hosted test into the uninstalled Client, under a fresh XDG profile.
#include <QAccessible>
#include <QCoreApplication>
#include <QElapsedTimer>
#include <QFile>
#include <QFont>
#include <QGuiApplication>
#include <QImage>
#include <QQmlContext>
#include <QQmlExpression>
#include <QQuickItem>
#include <QQuickWindow>
#include <QScreen>
#include <QSettings>
#include <QTest>
#include <QTimer>
#include <algorithm>
#include <cstdio>
#include <functional>

namespace {
void require(bool ok, const char* message)
{
    if (!ok) qFatal("Client navigation: %s", message);
}

void await(const std::function<bool()>& condition, const char* message)
{
    QElapsedTimer timer;
    timer.start();
    while (!condition() && timer.elapsed() < 6000) QTest::qWait(20);
    require(condition(), message);
}

QObject* named(QQmlContext* context, const char* id)
{
    auto* result = context->objectForName(QString::fromLatin1(id));
    require(result != nullptr, id);
    return result;
}

QVariant evaluate(QQmlContext* context, QObject* owner, const char* source)
{
    QQmlExpression expression(context, owner, QString::fromLatin1(source));
    auto result = expression.evaluate();
    if (expression.hasError()) qFatal("%s", qPrintable(expression.error().toString()));
    return result;
}

void invoke(QObject* object, const char* method)
{
    require(QMetaObject::invokeMethod(object, method), method);
}

void capture(QQuickWindow* window, const QString& name)
{
    QTest::qWait(120);
    const auto image = window->grabWindow();
    require(!image.isNull(), "capture");
    require(image.save(qEnvironmentVariable("PLANK_UI_REPORT") + "/" + name + ".png"), "save screenshot");
}

QQuickItem* scrollingViewport(QQuickItem* item)
{
    for (auto* view = item->parentItem(); view; view = view->parentItem()) {
        if (view->metaObject()->indexOfProperty("contentY") >= 0) return view;
    }
    qFatal("No scrolling viewport in the bookmark form");
}

void checkDisplayFit(QQuickWindow* window, QObject* editor, QObject* windowMode)
{
    auto* lastControl = qobject_cast<QQuickItem*>(windowMode);
    require(lastControl && lastControl->isVisible(), "desktop window mode control");
    auto* view = scrollingViewport(lastControl);
    auto* footer = editor->property("footer").value<QQuickItem*>();
    require(footer, "editor footer");
    const bool compact = qEnvironmentVariableIsSet("PLANK_UI_COMPACT_SCREEN");
    const auto frame = window->frameMargins();
    const int ceiling = window->screen()->availableGeometry().height() * 75 / 100 - frame.top() - frame.bottom();
    std::fprintf(stderr, "Displays: window %dx%d, ceiling %d, dialog %.0f, form %.0f, viewport %.0f\n",
                 window->width(), window->height(), ceiling, editor->property("implicitHeight").toReal(),
                 view->property("contentHeight").toReal(), view->height());
    await([&] {
        const qreal overflow = view->property("contentHeight").toReal() - view->height();
        return window->height() <= ceiling && (compact ? window->height() == ceiling && overflow > 1 :
                                                window->height() > 440 && overflow <= 1);
    }, "displays fit the active monitor or scroll at the ceiling");
    require(view->property("contentY").toReal() == view->property("originY").toReal(), "form starts at the top");
    if (compact) {
        view->setProperty("contentY", view->property("originY").toReal() +
                          view->property("contentHeight").toReal() - view->height());
    }
    const auto bottom = lastControl->mapToScene({0, lastControl->height()}).y();
    require(lastControl->mapToScene({}).y() >= view->mapToScene({}).y() && bottom <= footer->mapToScene({}).y(),
            "window mode is reachable above the footer");
    require(footer->mapToScene({0, footer->height()}).y() <= window->height(), "footer stays visible");
    if (compact) capture(window, "bookmark-scrolled-to-window-mode");
    view->setProperty("contentY", view->property("originY"));
}

void openBookmarkEditor(QObject* grid, int index)
{
    grid->setProperty("currentIndex", index);
    await([&] { return grid->property("currentItem").value<QObject*>() != nullptr; }, "selected row");
    auto* pc = qmlContext(grid);
    evaluate(pc, grid, "currentItem.pcContextMenu.open()");
    require(evaluate(pc, grid, "(function() { const menu = currentItem.pcContextMenu; for (let i = 0; i < menu.count; i++) { const entry = menu.itemAt(i); if (entry.objectName === 'editBookmarkAction') { entry.triggered(); return true; } } return false; })()").toBool(),
            "Edit bookmark action");
}

// Measure the open controls and chrome, independently of the requested window size.
qreal fittedHeight(QQuickWindow* window, QQuickItem* field)
{
    auto* viewport = scrollingViewport(field);
    return window->height() - viewport->height() + viewport->property("contentHeight").toReal();
}

void checkSessionPreview(QObject* preview)
{
    const auto graphics = preview->findChildren<QQuickItem*>();
    int count = 0;
    auto* view = preview->findChild<QQuickItem*>("bookmarkViewSize");
    auto* stream = preview->findChild<QQuickItem*>("bookmarkStreamSize");
    require(view && stream, "view and stream size rows");
    const auto title = view->property("title").toString();
    require((title == "Fullscreen" || title == QStringLiteral("Window ≈")) &&
            stream->property("title").toString() == "Stream" &&
            !view->property("value").toString().isEmpty() && !stream->property("value").toString().isEmpty(),
            "view and stream sizes have labeled values");
    await([&] { return view->isVisible() && stream->isVisible() &&
                       stream->mapToScene({}).y() >= view->mapToScene({0, view->height()}).y(); },
          "view and stream sizes occupy distinct rows");
    for (auto* item : graphics) {
        auto* accessible = QAccessible::queryAccessibleInterface(item);
        if (accessible && accessible->role() == QAccessible::Graphic) {
            require(accessible->text(QAccessible::Name) == QStringLiteral("Session preview"), "preview has a descriptive name");
            require(item->height() >= 144, "monitor drawing has room for legible labels");
            ++count;
        }
    }
    require(count == 1, "one session preview in the display editor");
}

void chooseResolution(QObject* box, const QString& text)
{
    int index = -1;
    require(QMetaObject::invokeMethod(box, "find", Q_RETURN_ARG(int, index), Q_ARG(QString, text),
                                     Q_ARG(Qt::MatchFlags, Qt::MatchFlags(Qt::MatchExactly))) &&
            index >= 0 && box->setProperty("currentIndex", index), "select supported virtual display resolution");
}

void checkVideoRow(QObject* source, QObject* profile)
{
    auto* left = qobject_cast<QQuickItem*>(source);
    auto* right = qobject_cast<QQuickItem*>(profile);
    await([&] { return left && right && left->isVisible() && right->isVisible() && right->width() > 0; },
          "both Video controls are visible");
    const QRectF capture = left->mapRectToScene(left->boundingRect());
    const QRectF encoding = right->mapRectToScene(right->boundingRect());
    require(capture.height() == encoding.height() &&
            (encoding.left() < capture.right() || qAbs(capture.top() - encoding.top()) < 1),
            "capture source and encoding profile have matching field height and row alignment");
    const auto* captureText = source->property("contentItem").value<QQuickItem*>();
    const auto* profileText = profile->property("contentItem").value<QQuickItem*>();
    require(captureText && profileText &&
            captureText->property("font").value<QFont>().pixelSize() == profileText->property("font").value<QFont>().pixelSize() &&
            captureText->property("color") == profileText->property("color"),
            "capture and profile use the same text size and color");
    require(right->isEnabled() == (profile->property("count").toInt() > 1), "single encoding profile is read-only");
}

void changeLinuxCapture(QObject* pages, QObject* source, QObject* profile, QObject* layout, QObject* preview, int nextSource)
{
    const auto hostRects = [&] { return preview->property("geometry").toMap().value("hostRects").toList(); };
    const QVariantList split{QRect(0, 0, 4096, 2160), QRect(4096, 0, 1024, 2160)};
    await([&] { return hostRects() == split; }, "configured two-display split");
    require(source->property("captureSource").toInt() != nextSource, "capture source changes during the test");
    pages->setProperty("currentPage", 2);
    checkVideoRow(source, profile);
    require(source->setProperty("currentIndex", nextSource), "select Linux capture source in Video");
    await([&] { return source->property("captureSource").toInt() == nextSource; }, "capture source selected");
    checkVideoRow(source, profile);
    pages->setProperty("currentPage", 1);
    await([&] { return layout->property("layoutChoice").toInt() == 3 && hostRects() == split; },
          "returning to Displays preserves the two-display layout and both resolutions");
}

void checkTwoBookmarks(QQuickWindow* window, QObject* grid)
{
    require(grid->property("count").toInt() == 2, "two saved bookmarks at startup");
    const int initial = window->height();
    const int cap = window->property("heightLimit").toInt();
    require(window->width() == qMin(775, window->screen()->availableGeometry().width()) &&
            initial == qMin(730, cap), "two saved bookmarks use the default launcher size");
    require(!window->property("manuallySized").toBool(), "initial platform sizing permits automatic fitting");
    capture(window, "workstations-two-bookmarks");
    openBookmarkEditor(grid, 0);
    auto* pc = qmlContext(grid);
    auto* editor = named(pc, "editBookmarkDialog");
    auto* pages = named(pc, "editPages");
    await([&] { return editor->property("opened").toBool(); }, "edit saved bookmark");
    evaluate(pc, grid, "editHostLayout.selectLayout(3)");
    chooseResolution(named(pc, "editVirtualMode1"), QStringLiteral("5120×2160"));
    chooseResolution(named(pc, "editVirtualMode2"), QStringLiteral("2560×1440"));
    qreal tallestBookmark = 0;
    const qreal editorHeight = editor->property("height").toReal();
    const QStringList fields{"editAddressText", "editWindowMode", "editBitrateSlider", "editUsb"};
    for (int i = 0; i < fields.size(); ++i) {
        pages->setProperty("currentPage", i);
        QTest::qWait(100);
        auto* field = qobject_cast<QQuickItem*>(named(pc, qPrintable(fields[i])));
        require(field && field->isVisible(), "measured an open bookmark tab");
        const qreal needed = fittedHeight(window, field);
        std::fprintf(stderr, "Bookmark tab %s needs %.0f pixels of launcher height\n", qPrintable(fields[i]), needed);
        tallestBookmark = std::max(tallestBookmark, needed);
        require(editor->property("height").toReal() == editorHeight, "bookmark tabs keep one editor height");
        require(window->height() == initial, "opening bookmark tabs preserves launch height");
        if (i == 1) {
            auto* diagram = named(pc, "editDisplayPreview");
            const auto geometry = [&] { return diagram->property("geometry").toMap(); };
            await([&] { return geometry().value("streamSize").toSize() == QSize(7680, 2160); }, "native ultrawide stream");
            checkSessionPreview(diagram);
            capture(window, "bookmark-displays-two-bookmarks");
            auto* scaling = named(pc, "editScalingChoice");
            scaling->setProperty("currentIndex", 1);
            await([&] { return geometry().value("hostToStreamScale").toDouble() > 0 &&
                               geometry().value("hostToStreamScale").toDouble() < 1; }, "scaled unequal monitor stream");
            checkSessionPreview(diagram);
            capture(window, "bookmark-displays-scaled-unequal");
            scaling->setProperty("currentIndex", 0);
        }
    }
    invoke(editor, "reject");
    await([&] { return !editor->property("visible").toBool(); }, "dismiss saved bookmark");
    auto* context = qmlContext(window);
    auto* stack = named(context, "stackView");
    invoke(named(context, "settingsButton"), "clicked");
    await([&] { return stack->property("currentItem").value<QObject*>() != grid; }, "open Preferences");
    auto* settings = stack->property("currentItem").value<QObject*>();
    for (int category = 0; category < 5; ++category) {
        settings->setProperty("category", category);
        QTest::qWait(100);
        require(window->height() == initial, "opening Preferences preserves launch height");
    }
    std::fprintf(stderr, "Two saved bookmarks: screen %dx%d, window %dx%d, editor %.0f, tallest bookmark needs %d, ceiling %d\n",
                 window->screen()->geometry().width(), window->screen()->geometry().height(),
                 window->width(), initial, editorHeight, qCeil(tallestBookmark), cap);
    if (initial == 730)
        require(initial >= qCeil(tallestBookmark) - 1, "all bookmark controls fit the standard launcher");
}

void checkHeadlessBookmark(QQuickWindow* window, QObject* grid)
{
    auto* pc = qmlContext(grid);
    auto* edit = named(pc, "editBookmarkDialog");
    auto* layout = named(pc, "editHostLayout");
    const auto savedLayout = [&] { return evaluate(pc, grid, "computerModel.plankHostLayoutChoice(0)").toInt(); };
    require(grid->property("count").toInt() == 1 && savedLayout() == 1, "stored Match Host bookmark");
    require(evaluate(pc, grid, "computerModel.plankHostDisplayPolicy(0)").toInt() == 0, "cached headless topology");
    for (const bool save : {false, true}) {
        openBookmarkEditor(grid, 0);
        // Check synchronously, before the open animation can paint the first frame.
        require(layout->property("matchHostUnavailable").toBool() && layout->property("layoutChoice").toInt() == 0,
                "headless bookmark opens on Match Client immediately");
        await([&] { return edit->property("opened").toBool(); }, "headless editor opened");
        if (!save) capture(window, "bookmark-headless");
        invoke(edit, save ? "accept" : "reject");
        await([&] { return !edit->property("visible").toBool(); }, "headless editor closed");
        require(savedLayout() == (save ? 0 : 1), "only Save changes the stored layout");
    }
}

void navigate()
{
    QQuickWindow* window = nullptr;
    await([&] {
        for (auto* candidate : QGuiApplication::allWindows()) {
            auto* quick = qobject_cast<QQuickWindow*>(candidate);
            if (quick && quick->isVisible() && qmlContext(quick)) window = quick;
        }
        return window != nullptr;
    }, "visible launcher");
    auto* context = qmlContext(window);
    auto* stack = named(context, "stackView");
    auto* grid = stack->property("currentItem").value<QObject*>();
    require(grid, "bookmark list");
    if (qEnvironmentVariableIsSet("PLANK_UI_TWO_BOOKMARKS")) {
        checkTwoBookmarks(window, grid);
        QCoreApplication::quit();
        return;
    }
    if (qEnvironmentVariableIsSet("PLANK_UI_HEADLESS_TOPOLOGY")) {
        checkHeadlessBookmark(window, grid);
        QCoreApplication::quit();
        return;
    }
    require(grid->property("count").toInt() == 0, "empty isolated profile");
    auto* add = named(context, "addPcDialog");
    const int listHeight = window->height();
    require(!named(context, "preferencesLoader")->property("item").value<QQuickItem*>(),
            "Preferences are loaded only on request");
    const int heightLimit = window->property("heightLimit").toInt();
    std::fprintf(stderr, "Short list: window %dx%d, ceiling %d\n", window->width(), listHeight, heightLimit);
    require(window->width() == qMin(775, window->screen()->availableGeometry().width()) &&
            listHeight == qMin(730, heightLimit), "short lists use the default size within the monitor limit");
    for (const bool windowed : {false, true}) {
        invoke(named(context, "addPcButton"), "clicked");
        await([&] { return add->property("opened").toBool(); }, "add opened");
        auto* pages = named(context, "addPages");
        require(pages->property("currentPage").toInt() == 0, "start on connection tab");
        named(context, "addressText")->setProperty("text", "127.0.0.1");
        named(context, "nicknameText")->setProperty("text", windowed ? "Layout review" : "Flame finishing");
        pages->setProperty("currentPage", 1);
        require(!named(context, "addWindowMode")->property("startWindowed").toBool(), "Borderless initial value");
        named(context, "addWindowMode")->setProperty("startWindowed", windowed);
        if (windowed) {
            evaluate(context, window, "addHostLayout.selectLayout(1)");
            auto* preview = named(context, "addDisplayPreview");
            auto* view = preview->findChild<QQuickItem*>("bookmarkViewSize");
            auto* stream = preview->findChild<QQuickItem*>("bookmarkStreamSize");
            await([&] { return view && stream && view->isVisible() && !stream->isVisible() &&
                               !view->property("value").toString().isEmpty() &&
                               view->property("title").toString() == "Client displays"; },
                  "unavailable physical layout shows only the Client canvas size");
            evaluate(context, window, "addHostLayout.selectLayout(0)");
        } else {
            evaluate(context, window, "addHostLayout.selectLayout(3)");
            chooseResolution(named(context, "addVirtualMode1"), QStringLiteral("4096×2160"));
            chooseResolution(named(context, "addVirtualMode2"), QStringLiteral("1024×2160"));
            auto* diagram = named(context, "addDisplayPreview");
            auto preview = [&] { return diagram->property("geometry").toMap(); };
            changeLinuxCapture(pages, named(context, "addCaptureSource"), named(context, "addEncodingProfile"),
                               named(context, "addHostLayout"), diagram, 1);
            await([&] { return preview().value("streamSize").toSize() == QSize(5120, 2160); }, "two-display preview");
            checkSessionPreview(diagram);
            checkDisplayFit(window, add, named(context, "addWindowMode"));
            require(window->height() == listHeight, "two virtual displays keep the initial launcher height");
            auto* addFooter = add->property("footer").value<QQuickItem*>();
            const qreal footerY = addFooter->mapToScene({}).y();
            capture(window, "bookmark-displays");
            named(context, "addScalingChoice")->setProperty("currentIndex", 1);
            await([&] {
                const auto stream = preview().value("streamSize").toSize();
                return !stream.isEmpty() && stream.width() < 5120;
            }, "scaled stream follows the test monitor");
            capture(window, "bookmark-displays-scaled");
            const auto fullscreen = preview().value("viewSize").toSize();
            named(context, "addWindowMode")->setProperty("startWindowed", true);
            await([&] { return preview().value("viewSize").toSize().width() < fullscreen.width(); },
                  "windowed preview fits into the selected monitor");
            checkSessionPreview(diagram);
            capture(window, "bookmark-displays-windowed");
            named(context, "addScalingChoice")->setProperty("currentIndex", 0);
            named(context, "addWindowMode")->setProperty("startWindowed", false);
            pages->setProperty("currentPage", 2);
            auto* rate = named(context, "addBitrateSlider");
            auto* entry = rate->findChild<QObject*>("bookmarkBitrateEntry");
            require(entry != nullptr, "bookmark bitrate entry");
            auto* field = entry->property("contentItem").value<QQuickItem*>();
            require(field != nullptr, "editable bitrate field");
            field->forceActiveFocus();
            QTest::keyClick(window, Qt::Key_A, Qt::ControlModifier);
            for (auto key : {Qt::Key_4, Qt::Key_2, Qt::Key_Period, Qt::Key_5, Qt::Key_Return})
                QTest::keyClick(window, key);
            require(rate->property("value").toInt() == 42500, "keyboard bitrate updates slider");
            capture(window, "bookmark-video");
            require(window->height() == listHeight && addFooter->mapToScene({}).y() == footerY,
                    "bookmark action buttons stay in place across tabs");
            QTest::mouseClick(window, Qt::LeftButton, Qt::NoModifier, QPoint(2, 3));
            require(add->property("opened").toBool(), "outside click retained draft");
        }
        invoke(add, "accept");
        await([&] { return !add->property("visible").toBool() && grid->property("count").toInt() == (windowed ? 2 : 1); }, "save independent bookmark");
        await([&] { return window->height() == listHeight; }, "restore the short bookmark list");
    }
    capture(window, "workstations");
    auto* pc = qmlContext(grid);
    QQuickItem* row = nullptr;
    require(QMetaObject::invokeMethod(grid, "itemAtIndex", Q_RETURN_ARG(QQuickItem*, row), Q_ARG(int, 0)) && row,
            "first bookmark row");
    auto* bar = window->property("header").value<QQuickItem*>();
    require(bar && bar->height() == 52 && qRound(row->mapToItem(bar, QPointF()).y() - bar->height()) == 0,
            "bookmark list starts directly below the compact launcher bar");
    auto* platform = row->findChild<QQuickItem*>("bookmarkPlatform");
    auto* name = row->findChild<QQuickItem*>("bookmarkName");
    auto* actions = row->findChild<QQuickItem*>("bookmarkActions");
    require(platform && name && actions &&
            platform->property("source").toUrl().fileName() == "linux.svg" &&
            qRound(platform->mapToScene({}).x()) == 21 &&
            qRound(name->mapToScene({}).x() - platform->mapToScene({platform->width(), 0}).x()) == 14 &&
            qRound(window->width() - actions->mapToScene({actions->width(), 0}).x()) == 12,
            "bookmark platform, label and actions use the launcher insets");
    require(evaluate(pc, grid, "computerModel.plankStartWindowed(0) !== computerModel.plankStartWindowed(1)").toBool(), "independent modes on one host");
    const int first = evaluate(pc, grid, "computerModel.plankStartWindowed(0) ? 1 : 0").toInt();
    openBookmarkEditor(grid, first);
    auto* edit = named(pc, "editBookmarkDialog");
    await([&] { return edit->property("opened").toBool(); }, "edit from row menu");
    require(named(pc, "editPages")->property("currentPage").toInt() == 1, "edit display tab");
    auto* editPreview = named(pc, "editDisplayPreview");
    require(named(pc, "editCaptureSource")->property("captureSource").toInt() == 1, "saved Native X11 source");
    changeLinuxCapture(named(pc, "editPages"), named(pc, "editCaptureSource"), named(pc, "editEncodingProfile"),
                       named(pc, "editHostLayout"), editPreview, 0);
    chooseResolution(named(pc, "editVirtualMode1"), QStringLiteral("3840×2160"));
    named(pc, "editVirtualMode2")->setProperty("currentIndex", 2);
    await([&] {
        const auto rectangles = editPreview->property("geometry").toMap().value("hostRects").toList();
        return rectangles.size() == 2 && rectangles[1].toRect() == QRect(3840, 0, 1920, 1080);
    }, "edit preview responds to unequal monitor heights");
    checkSessionPreview(editPreview);
    checkDisplayFit(window, edit, named(pc, "editWindowMode"));
    const qreal shortEditorHeight = edit->property("height").toReal();
    capture(window, "bookmark-displays-mixed-height");
    named(pc, "editPages")->setProperty("currentPage", 2);
    await([&] { return named(pc, "editBitrateSlider")->property("value").toInt() == 42500; },
          "saved profile bitrate in reopened bookmark");
    invoke(edit, "reject");
    await([&] { return !edit->property("visible").toBool(); }, "edit dismissed");
    auto* login = named(pc, "loginDialog");
    login->setProperty("pcIndex", 0);
    login->setProperty("workstationName", "Flame finishing");
    login->setProperty("workstationAddress", "finish.example");
    invoke(login, "open");
    await([&] { return login->property("opened").toBool(); }, "sign-in opened");
    named(pc,"usernameField")->setProperty("text","demo.operator");
    capture(window, "workstation-sign-in");
    auto* footer = login->property("footer").value<QQuickItem*>();
    require(footer, "sign-in footer");
    for (auto* button : footer->findChildren<QQuickItem*>()) {
        if (button->metaObject()->indexOfSignal("clicked()") < 0) continue;
        const auto bounds = button->mapRectToItem(footer, button->boundingRect());
        require(bounds.top() >= 13 && footer->height() - bounds.bottom() >= 13, "inset footer buttons");
    }
    invoke(login, "reject");
    await([&] { return !login->property("visible").toBool(); }, "close sign-in");
    invoke(named(context, "settingsButton"), "clicked");
    await([&] { return stack->property("currentItem").value<QObject*>() != grid; }, "preferences from short list");
    auto* shortSettings = stack->property("currentItem").value<QObject*>();
    for (int category = 0; category != 5; ++category) {
        shortSettings->setProperty("category", category);
        QTest::qWait(60);
        auto* networkSection = shortSettings->findChild<QQuickItem*>("transportPreferences");
        require(networkSection && networkSection->isVisible() == (category == 4), "transport controls appear in Network");
        require(window->height() == listHeight, "Preferences categories keep the short list height");
        if (category == 1) {
            auto* preferences = qmlContext(shortSettings);
            auto* fps = named(preferences, "fpsComboBox");
            auto* dialog = named(preferences, "customFpsDialog");
            auto* field = named(preferences, "fpsField");
            const int saved = fps->property("currentIndex").toInt();
            auto openCustom = [&] {
                evaluate(preferences, shortSettings, "fpsComboBox.currentIndex = fpsComboBox.count - 1");
                evaluate(preferences, shortSettings, "fpsComboBox.activated(fpsComboBox.currentIndex)");
                await([&] { return dialog->property("opened").toBool() &&
                                   field->property("activeFocus").toBool(); }, "custom frame rate editor");
            };
            openCustom();
            QTest::keyClick(window, Qt::Key_Escape);
            await([&] { return !dialog->property("visible").toBool() &&
                               fps->property("currentIndex").toInt() == saved; }, "cancel restores previous rate");
            openCustom();
            field->setProperty("text", "4");
            QTest::keyClick(window, Qt::Key_Return);
            require(dialog->property("opened").toBool(), "invalid rate stays in the editor");
            field->setProperty("text", "48");
            capture(window, "preferences-custom-rate");
            QTest::keyClick(window, Qt::Key_Return);
            await([&] { return !dialog->property("visible").toBool() &&
                               fps->property("currentText").toString() == "Custom (48 FPS)"; },
                  "confirm custom rate with Return");
        }
    }
    invoke(named(context, "backButton"), "clicked");
    await([&] { return stack->property("currentItem").value<QObject*>() == grid; }, "return to short list");
    auto addAnother = [&](int index) {
        invoke(add, "open");
        await([&] { return add->property("opened").toBool(); }, "open bookmark for sizing");
        const qreal room = window->height() - window->property("chromeHeight").toInt() -
                           2 * add->property("verticalMargin").toReal();
        require(add->property("height").toReal() == std::min(shortEditorHeight, room),
                "Add bookmark keeps its height and fits a smaller manual window");
        named(context, "addressText")->setProperty("text", "127.0.0.1");
        named(context, "nicknameText")->setProperty("text", QStringLiteral("Review %1").arg(index));
        invoke(add, "accept");
        await([&] { return !add->property("visible").toBool() && grid->property("count").toInt() == index; },
              "add bookmark for sizing");
    };
    const int startHeight = window->height();
    for (int count = 3; count <= 16; ++count) {
        addAnother(count);
        const int expected = qMin(heightLimit, qMax(730, qCeil(grid->property("bookmarkListHeight").toReal()) +
                                                    window->property("chromeHeight").toInt()));
        await([&] { return window->height() == expected; }, "list grows only when an additional row needs room");
    }
    const auto frame = window->frameMargins();
    const int ceiling = window->screen()->availableGeometry().height() * 75 / 100 - frame.top() - frame.bottom();
    await([&] { return window->height() == ceiling; }, "grow to 75% of the current screen");
    require(window->height() >= startHeight && grid->property("contentHeight").toReal() > grid->property("height").toReal(),
            "long list scrolls within the window");
    capture(window, "workstations-long-list");
    openBookmarkEditor(grid, 0);
    await([&] { return edit->property("opened").toBool(); }, "edit from a long list");
    require(edit->property("height").toReal() == shortEditorHeight, "the editor does not grow with the bookmark list");
    auto* editorParent = edit->property("parent").value<QQuickItem*>();
    require(editorParent && qAbs(2 * edit->property("y").toReal() + shortEditorHeight - editorParent->height()) <= 1,
            "the editor stays centered in the taller launcher");
    std::fprintf(stderr, "Long list: window %dx%d, editor %.0f, short-list editor %.0f\n",
                 window->width(), window->height(), edit->property("height").toReal(), shortEditorHeight);
    capture(window, "bookmark-editor-long-list");
    invoke(edit, "reject");
    await([&] { return !edit->property("visible").toBool(); }, "close the editor over a long list");
    invoke(named(context, "settingsButton"), "clicked");
    await([&] { return stack->property("currentItem").value<QObject*>() != grid; }, "preferences opened");
    auto* settings = stack->property("currentItem").value<QObject*>();
    for (int category = 0; category != 5; ++category) {
        require(settings->setProperty("category", category), "select preferences category");
        require(window->height() == ceiling, "Preferences keep the long list height");
        capture(window, QStringLiteral("preferences-%1").arg(category));
    }
    window->resize(550, 440);
    auto* settingsContext = qmlContext(settings);
    auto* selector = named(settingsContext, "categorySelector");
    await([&] { return selector->property("visible").toBool() &&
                       named(settingsContext, "unreachableTimeoutSpinBox")->property("width").toInt() >= 120; },
          "network controls fit a compact window");
    require(selector->property("currentIndex").toInt() == 4, "compact navigation retains the category");
    capture(window, "preferences-compact");
    invoke(named(context, "backButton"), "clicked");
    await([&] { return stack->property("currentItem").value<QObject*>() == grid; }, "back to workstations");
    addAnother(17);
    require(window->height() == 440, "manual height survives navigation and bookmark changes");
    qInfo("client_navigation=pass");
    QCoreApplication::quit();
}
void start()
{
    if (qEnvironmentVariableIsSet("PLANK_UI_TWO_BOOKMARKS")) {
        QSettings settings;
        require(!settings.contains("hosts/size"), "empty fixture for two saved bookmarks");
        settings.beginWriteArray("hosts", 2);
        for (int n = 0; n < 2; ++n) {
            settings.setArrayIndex(n);
            settings.setValue("uuid", QStringLiteral("plank-bookmark-example-%1").arg(n));
            settings.setValue("hostname", QStringLiteral("Desktop %1").arg(n + 1));
            settings.setValue("manualaddress", "127.0.0.1");
        }
        settings.endArray();
        settings.sync();
        require(settings.status() == QSettings::NoError, "two bookmarks saved before launch");
    }
    if (qEnvironmentVariableIsSet("PLANK_UI_HEADLESS_TOPOLOGY")) {
        QFile topology(qEnvironmentVariable("PLANK_UI_HEADLESS_TOPOLOGY"));
        require(topology.open(QIODevice::ReadOnly), "headless fixture");
        QSettings settings;
        require(!settings.contains("hosts/size"), "fresh settings for headless test");
        settings.beginWriteArray("hosts", 1);
        settings.setArrayIndex(0);
        settings.setValue("uuid", "plank-bookmark-headless-example");
        settings.setValue("hostname", "Headless finishing workstation");
        settings.setValue("manualaddress", "127.0.0.1");
        settings.setValue("plank-host-layout", "physical");
        settings.setValue("plank-output-topology", topology.readAll());
        settings.endArray();
        settings.sync();
        require(settings.status() == QSettings::NoError, "saved headless fixture");
    }
    QTimer::singleShot(1000, qApp, navigate);
}
}
Q_COREAPP_STARTUP_FUNCTION(start)
