#pragma once

#include <QByteArray>
#include <QVariantMap>

namespace TangentBookmarks {
constexpr int maximumPanels = 8;
constexpr int keyBytes = 32;

// Bookmarks store local opaque selection keys and short display labels.
// A missing key or malformed configuration must never enable all panels.
inline QVariantMap checked(const QVariantMap& selection)
{
    if (selection.size() > maximumPanels) return {};
    QVariantMap result;
    for (auto i = selection.begin(); i != selection.end(); ++i) {
        const auto key = i.key().toLatin1();
        const auto label = i.value().toString();
        if (key.size() != keyBytes * 2 || QByteArray::fromHex(key).toHex() != key ||
                label.isEmpty() || label.size() > 96) continue;
        result.insert(i.key(), label);
    }
    return result;
}

inline QByteArray packedKeys(const QVariantMap& selection)
{
    QByteArray result;
    for (const auto& key : checked(selection).keys()) result += QByteArray::fromHex(key.toLatin1());
    return result;
}
}
