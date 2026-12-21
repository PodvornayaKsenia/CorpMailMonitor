#include "Database.h"
#include <QFile>
#include <QCoreApplication>
#include <QRegularExpression>
#include <QSqlError>


Database::Database()
	: connection(QSqlDatabase::addDatabase("QPSQL"))
{
	connection.setHostName(qEnvironmentVariable("PGHOST","db"));
	connection.setPort(qEnvironmentVariable("PGPORT","5432").toInt());
	connection.setDatabaseName("corp");
	connection.setConnectOptions("connect_timeout=4");
}


QSqlQuery Database::Run(const QString& file, const QVariantMap& values) const
{
	QFile source(QCoreApplication::applicationDirPath()+"/sql/" + file + ".sql");
	if (!source.open(QIODevice::ReadOnly))
		throw DatabaseError("Файл запроса отсутствует: " + file);
	QByteArray bytes = source.readAll();
	if (source.error()!=QFileDevice::NoError || bytes.trimmed().isEmpty())
		throw DatabaseError("Не удалось прочитать файл запроса: "+file);
	QString command = QString::fromUtf8(bytes);
	source.close();
	QSqlQuery query(connection);
	if (!query.prepare(command))
		throw DatabaseError("Не удалось подготовить запрос. Проверьте соединение и версию схемы.");
	for (QVariantMap::const_iterator it = values.begin(); it != values.end(); ++it)
		query.bindValue(":" + it.key(),it.value());
	if (query.exec())
		return query;

	QString code = query.lastError().nativeErrorCode();
	if (code.contains("23505"))
		throw InputError("Логин или почта уже заняты.");
	if (code.contains("P0005"))
		throw InputError("Выберите активного сотрудника или специалиста ИБ.");
	if (code.contains("P0008"))
		throw InputError("Время настройки истекло. Повторите make init.");
	if (code.contains("P0007"))
		throw InputError("Проверьте период, отбор и количество писем в файле отчёта.");
	if (code.contains("P0006"))
		throw InputError("В копии у сотрудника другой адрес.");
	if (code.contains("P0003") || code.contains("22P02"))
		throw DatabaseError("Копия повреждена или создана с другим ключом.");
	if (code.contains("57014") || code.contains("55P03")) throw TimeoutError("Истекло время выполнения или ожидания блокировки.");
	if (code.contains("P0002"))
		throw DatabaseError("Запись изменилась или уже обработана. Обновите список.");
	if (code.contains("42501"))
		throw DatabaseError("Недостаточно прав для этой операции.");
	if (code.startsWith("22") || code.startsWith("23"))
		throw DatabaseError("Проверьте введённые поля, длину текста и диапазон значений.");
	throw DatabaseError("Операция не подтверждена. Проверьте подключение и обновите список перед повтором.");
}
