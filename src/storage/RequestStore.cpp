#include "RequestStore.h"

QSqlQuery RequestStore::Decide(Database& db, const QString& id, bool approve)
{
	return db.Run("decide",{{"key",id},{"approve",approve}});
}

QSqlQuery RequestStore::Submit(Database& db, const QVariantMap& entry)
{
	return db.Run("submit",entry);
}
