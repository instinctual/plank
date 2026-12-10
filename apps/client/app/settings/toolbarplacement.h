#pragma once

#include <QSettings>

struct ToolbarPlacement
{
    Qt::Edge edge = Qt::TopEdge;
    // Fraction of the space available for travel along the dock.
    qreal position = 0.5;

    static ToolbarPlacement load(const QSettings& settings)
    {
        ToolbarPlacement result;
        const auto dock = settings.value(QStringLiteral("plank-toolbar-dock")).toString();
        if (dock == QStringLiteral("left")) result.edge = Qt::LeftEdge;
        else if (dock == QStringLiteral("right")) result.edge = Qt::RightEdge;

        bool ok;
        const auto fraction = settings.value(QStringLiteral("plank-toolbar-position")).toDouble(&ok);
        if (ok && fraction >= 0 && fraction <= 1) result.position = fraction;
        return result;
    }

    void save(QSettings& settings) const
    {
        const QString dock = edge == Qt::LeftEdge ? QStringLiteral("left") :
                             edge == Qt::RightEdge ? QStringLiteral("right") : QStringLiteral("top");
        settings.setValue(QStringLiteral("plank-toolbar-dock"), dock);
        settings.setValue(QStringLiteral("plank-toolbar-position"), position);
    }
};
