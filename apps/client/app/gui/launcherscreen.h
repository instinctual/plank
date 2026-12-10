#pragma once

#include <QEvent>
#include <QObject>
#include <QPointer>
#include <QScreen>
#include <QWindow>

class LauncherScreen : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QWindow* window READ window WRITE setWindow NOTIFY windowChanged)
    Q_PROPERTY(int heightLimit READ heightLimit NOTIFY heightLimitChanged)

public:
    QWindow* window() const { return m_Window; }

    void setWindow(QWindow* window)
    {
        if (window == m_Window) return;
        if (m_Window) {
            m_Window->removeEventFilter(this);
            disconnect(m_Window, nullptr, this, nullptr);
        }
        m_Window = window;
        if (window) {
            window->installEventFilter(this);
            connect(window, &QWindow::screenChanged, this, &LauncherScreen::observeScreen);
        }
        observeScreen(window ? window->screen() : nullptr);
        emit windowChanged();
    }

    int heightLimit() const { return m_HeightLimit; }

signals:
    void windowChanged();
    void heightLimitChanged();
    void windowExposed();

private:
    bool eventFilter(QObject* object, QEvent* event) override
    {
        // The window manager can supply frame margins after visibilityChanged.
        if (object == m_Window && (event->type() == QEvent::Expose || event->type() == QEvent::Resize)) {
            updateLimit();
            if (event->type() == QEvent::Expose && m_Window->isExposed()) emit windowExposed();
        }
        return false;
    }

    void observeScreen(QScreen* screen)
    {
        if (m_Screen) disconnect(m_Screen, nullptr, this, nullptr);
        m_Screen = screen;
        if (screen)
            connect(screen, &QScreen::availableGeometryChanged, this, &LauncherScreen::updateLimit);
        updateLimit();
    }

    void updateLimit()
    {
        int limit = 0;
        if (m_Window && m_Screen && !m_Screen->availableGeometry().isEmpty()) {
            const auto frame = m_Window->frameMargins();
            limit = qMax(1, m_Screen->availableGeometry().height() * 75 / 100 - frame.top() - frame.bottom());
        }
        if (limit == m_HeightLimit) return;
        m_HeightLimit = limit;
        emit heightLimitChanged();
    }

    QPointer<QWindow> m_Window;
    QPointer<QScreen> m_Screen;
    int m_HeightLimit = 0;
};
