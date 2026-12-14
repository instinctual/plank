#include "nvaddress.h"

#include <QHostAddress>
#include <utility>

NvAddress::NvAddress(QString addr, uint16_t port)
    : m_Address(std::move(addr)), m_Port(port)
{
}

uint16_t NvAddress::port() const
{
    return m_Port;
}

QString NvAddress::address() const
{
    return m_Address;
}

bool NvAddress::isNull() const
{
    return m_Address.isEmpty();
}

QString NvAddress::toString() const
{
    if (m_Address.isEmpty()) {
        return "<NULL>";
    }

    if (QHostAddress(m_Address).protocol() == QAbstractSocket::IPv6Protocol) {
        return QString("[%1]:%2").arg(m_Address).arg(m_Port);
    }
    else {
        return QString("%1:%2").arg(m_Address).arg(m_Port);
    }
}
