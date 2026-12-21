#pragma once
#include "Database.h"
#include <QDate>

namespace MailEventStore
{
	QSqlQuery Read(Database& db, const QVariantMap& filter);
	QSqlQuery Remove(Database& db, const QString& id, const QVariant& version);
	QSqlQuery DecideRequest(Database& db, const QString& id, bool approve);
}
