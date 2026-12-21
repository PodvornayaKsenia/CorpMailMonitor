#include "ReportStore.h"

QSqlQuery ReportStore::Save(Database& db, const QDate& first, const QDate& last, int mode, bool sorted, const QString& direction)
{
	return db.Run("saveReport",{{"first",first.toString(Qt::ISODate)},{"last",last.toString(Qt::ISODate)},{"mode",mode},{"sorted",sorted},{"direction",direction}});
}

QSqlQuery ReportStore::Compare(Database& db, const QString& first, const QString& second)
{
	return db.Run("compareReports",{{"first",first},{"second",second}});
}
