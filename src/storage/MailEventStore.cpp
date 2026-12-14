#include "MailEventStore.h"

QSqlQuery MailEventStore::Read(Database& db, const QVariantMap& filter)
{
	return db.Run("journal",filter);
}

QSqlQuery MailEventStore::Remove(Database& db, const QString& id, const QVariant& version)
{
	return db.Run("remove",{{"key",id},{"version",version}});
}
