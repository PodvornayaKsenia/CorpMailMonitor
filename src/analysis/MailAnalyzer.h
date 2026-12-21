#pragma once
#include <QJsonObject>
#include <QStringList>

class Database;

class MailAnalyzer
{
	public:
		QJsonObject settings;
		int revision = 0;

		explicit MailAnalyzer(Database& database);
		void Save(Database& database);
		int Import(Database& database, const QString& file, const QString& login, const QString& email);
		QJsonObject Check(QJsonObject letter, const QString& email) const;
};
