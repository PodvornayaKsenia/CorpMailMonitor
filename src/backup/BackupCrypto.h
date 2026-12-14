#pragma once

#include <QByteArray>
#include <QString>

namespace BackupCrypto
{
	constexpr int headerSize = 48;
	bool IsEncrypted(const QByteArray& data);
	void CheckPassword(const QString& password);
	QByteArray Encrypt(const QByteArray& data, const QString& password);
	QByteArray Decrypt(const QByteArray& data, const QString& password);
}
