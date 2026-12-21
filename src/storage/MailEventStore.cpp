#include "MailEventStore.h"

QSqlQuery MailEventStore::Read(Database& db, const QVariantMap& filter)
{
	return db.Run("journal",filter);
}

QSqlQuery MailEventStore::Remove(Database& db, const QString& id, const QVariant& version)
{
	return db.Run("removeEvent",{{"key",id},{"version",version}});
}

QSqlQuery MailEventStore::DecideRequest(Database& db, const QString& id, bool approve)
{
	return db.Run("decideRequest",{{"key",id},{"approve",approve}});
}
