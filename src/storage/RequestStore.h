#pragma once
#include "Database.h"
#include <QDate>

namespace RequestStore
{
	QSqlQuery Decide(Database& db, const QString& id, bool approve);
	QSqlQuery Submit(Database& db, const QVariantMap& entry);
}
