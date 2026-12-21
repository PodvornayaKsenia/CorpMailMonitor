#pragma once
#include <QSqlDatabase>
#include <QJsonObject>

class BackupPreview
{
	public:
		BackupPreview();
		~BackupPreview();
		QJsonObject Load(const QString& data, const QString& password);

	private:
		QSqlDatabase connection;
};
