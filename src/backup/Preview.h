#pragma once
#include <QSqlDatabase>
#include <QJsonObject>

class Preview
{
	public:
		Preview();
		~Preview();
		QJsonObject Load(const QString& data, const QString& password);

	private:
		QSqlDatabase connection;
};
