#pragma once

#include <QString>
#include <cstdint>

class NvAddress
{
public:
    NvAddress() = default;
    explicit NvAddress(QString addr, uint16_t port);

    uint16_t port() const;

    QString address() const;

    bool isNull() const;
    QString toString() const;

    bool operator==(const NvAddress& other) const
    {
        return m_Address == other.m_Address &&
                m_Port == other.m_Port;
    }

    bool operator!=(const NvAddress& other) const
    {
        return !operator==(other);
    }

private:
    QString m_Address;
    uint16_t m_Port = 0;
};
