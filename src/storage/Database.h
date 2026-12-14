#pragma once

#include <QMap>
#include <QSqlDatabase>
#include <QSqlQuery>
#include <QVariant>
#include <stdexcept>

using namespace std;

#include "Errors.h"
class Database
{
	public:
		QSqlDatabase connection;
		QString login;
		bool security = false;
		bool admin = false;

		Database();
		bool temporary = false;
		bool FirstRun();
		void CreateUser(const QString& name, const QString& email, const QString& job, const QString& password);
		void ChangePassword(const QString& password);
		void Open(const QString& name, const QString& password);
		QSqlQuery Run(const QString& file, const QVariantMap& values = {}) const;
};
