#pragma once
#include "Database.h"
#include <QDate>

namespace ReportStore
{
	QSqlQuery Save(Database& db, const QDate& first, const QDate& last, int mode, bool sorted, const QString& direction);
	QSqlQuery Compare(Database& db, const QString& first, const QString& second);
}
