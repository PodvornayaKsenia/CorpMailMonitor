#include "BackupPreview.h"
#include "Errors.h"
#include <QJsonDocument>
#include <QSqlQuery>
#include <QVariant>

BackupPreview::BackupPreview()
	: connection(QSqlDatabase::addDatabase("QPSQL","preview"))
{
	connection.setHostName(qEnvironmentVariable("PREVIEW_HOST","preview"));
	connection.setPort(qEnvironmentVariable("PREVIEW_PORT","5432").toInt());
	connection.setDatabaseName("preview");
	connection.setConnectOptions("connect_timeout=4");
}

BackupPreview::~BackupPreview()
{
	connection.close();
	connection = QSqlDatabase();
	QSqlDatabase::removeDatabase("preview");
}

QJsonObject BackupPreview::Load(const QString& data, const QString& password)
{
	if (!connection.open("reader",password))
		throw DatabaseError("Проверьте пароль администратора ИБ и доступность тестовой базы.");
	QSqlQuery query(connection);
	if (!query.exec("CREATE TEMP TABLE snapshot(data jsonb NOT NULL)"))
		throw DatabaseError("Не удалось создать временную таблицу.");
	if (!query.prepare("INSERT INTO snapshot VALUES(CAST(:data AS jsonb))"))
		throw DatabaseError("Не удалось подготовить загрузку.");
	query.bindValue(":data",data);
	if (!query.exec() || !query.exec("SET default_transaction_read_only = on"))
		throw DatabaseError("Не удалось загрузить тестовую копию.");
	if (!query.exec("SELECT data::text FROM snapshot") || !query.next())
		throw DatabaseError("Ошибка чтения временной таблицы.");
	QJsonDocument document = QJsonDocument::fromJson(query.value(0).toString().toUtf8());
	if (!document.isObject())
		throw InputError("Ошибка структуры копии.");
	return document.object();
}
