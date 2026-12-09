#pragma once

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
        if (m_Window) disconnect(m_Window, nullptr, this, nullptr);
        m_Window = window;
        if (window) {
            connect(window, &QWindow::screenChanged, this, &LauncherScreen::observeScreen);
            // Native frame margins become available once the window is shown.
            connect(window, &QWindow::visibilityChanged, this, &LauncherScreen::heightLimitChanged);
        }
        observeScreen(window ? window->screen() : nullptr);
        emit windowChanged();
    }

    int heightLimit() const
    {
        if (!m_Window || !m_Screen || m_Screen->availableGeometry().isEmpty()) return 0;
        const auto frame = m_Window->frameMargins();
        return qMax(1, m_Screen->availableGeometry().height() * 66 / 100 - frame.top() - frame.bottom());
    }

signals:
    void windowChanged();
    void heightLimitChanged();

private:
    void observeScreen(QScreen* screen)
    {
        if (m_Screen) disconnect(m_Screen, nullptr, this, nullptr);
        m_Screen = screen;
        if (screen)
            connect(screen, &QScreen::availableGeometryChanged, this, &LauncherScreen::heightLimitChanged);
        emit heightLimitChanged();
    }

    QPointer<QWindow> m_Window;
    QPointer<QScreen> m_Screen;
};
