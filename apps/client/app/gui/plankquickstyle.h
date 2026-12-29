#pragma once

#include <QQuickStyle>
#include <QtGlobal>

// Set the controls style before creating any QML engine. The Mac installer's
// separate permission window deliberately keeps its native controls.
inline void applyPlankQuickStyle()
{
    qputenv("QT_QUICK_CONTROLS_MATERIAL_THEME", "Dark");
    if (!qEnvironmentVariableIsSet("QT_QUICK_CONTROLS_MATERIAL_VARIANT"))
        qputenv("QT_QUICK_CONTROLS_MATERIAL_VARIANT", "Dense");
    if (!qEnvironmentVariableIsSet("QT_QUICK_CONTROLS_MATERIAL_ACCENT"))
        qputenv("QT_QUICK_CONTROLS_MATERIAL_ACCENT", "#9ad4ff");
    if (!qEnvironmentVariableIsSet("QT_QUICK_CONTROLS_MATERIAL_PRIMARY"))
        qputenv("QT_QUICK_CONTROLS_MATERIAL_PRIMARY", "#2b2f34");
    QQuickStyle::setStyle(QStringLiteral("Material"));
}
