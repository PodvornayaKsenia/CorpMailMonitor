#include "BackupService.h"
#include "BackupCrypto.h"
#include <QSaveFile>
#include <QFileInfo>

BackupService::BackupService(Database& database)
	: db(database)
{
}

void BackupService::CheckAccess()
{
	if (!db.admin || !db.connection.isOpen())
		throw InputError("Нужно войти как администратор ИБ.");
}

void BackupService::Export(const QString& path, const QString& password)
{
	CheckAccess();
	BackupCrypto::CheckPassword(password);
	QSqlQuery result = db.Run("exportCopy");
	if (!result.next())
		throw DatabaseError("Не удалось собрать данные.");
	QByteArray bytes = result.value(0).toString().toUtf8();
	if (bytes.isEmpty() || bytes.size() > limit)
		throw InputError("Размер копии за пределами допустимых 16 МБ.");

	bytes = BackupCrypto::Encrypt(bytes, password);

	QFileInfo target(path);
	if (target.isSymLink() || target.exists())
		throw InputError("Укажите новое имя файла. Существующие копии сохраняются.");
	QSaveFile file(path);
	if (!file.open(QIODevice::WriteOnly) ||
		!file.setPermissions(QFileDevice::ReadOwner | QFileDevice::WriteOwner) ||
		file.write(bytes) != bytes.size() || !file.commit())
		throw InputError("Не удалось записать копию. Проверьте папку и свободное место.");
}

QString BackupService::Read(const QString& path, const QString& password)
{
	CheckAccess();
	QFileInfo source(path);
	int limitOnDisk = limit+BackupCrypto::headerSize;
	if (source.isSymLink() || !source.isFile() || source.size() > limitOnDisk)
		throw InputError("Выберите файл резервной копии размером до 16 МБ.");

	QFile file(path);
	if (!file.open(QIODevice::ReadOnly))
		throw InputError("Нет доступа к файлу.");

	QByteArray bytes = file.read(limitOnDisk+1);
	if (file.error() != QFile::NoError || bytes.isEmpty() || bytes.size() > limitOnDisk)
		throw InputError("Не удалось прочитать копию.");

	if (BackupCrypto::IsEncrypted(bytes) || source.suffix().compare("cmb", Qt::CaseInsensitive) == 0)
		bytes = BackupCrypto::Decrypt(bytes, password);
	else if (source.suffix().compare("json", Qt::CaseInsensitive) != 0)
		throw InputError("Поддерживаются копии .cmb и старые копии .json.");

	if (bytes.size() > limit || bytes.contains('\0'))
		throw InputError("Неверный формат данных копии.");
	return QString::fromUtf8(bytes);
}

QString BackupService::Verify(const QString& data)
{
	CheckAccess();
	QSqlQuery result = db.Run("checkCopy", {{"copy", data}});
	if (!result.next())
		throw DatabaseError("Не удалось проверить копию.");
	return result.value(0).toString();
}

void BackupService::Restore(const QString& data, const QString& safetyPath, const QString& password)
{
	Verify(data);
	BackupCrypto::CheckPassword(password);
	if (!db.connection.transaction())
		throw DatabaseError("Не удалось начать восстановление.");
	try
	{
		// Пока сохраняется текущая версия, другие пользователи не могут менять записи.
		db.Run("lockCopy");
		Export(safetyPath, password);
		db.Run("restoreCopy", {{"copy", data}});
		if (!db.connection.commit())
			throw DatabaseError("Результат не подтверждён. Проверьте состояние базы.");
	}
	catch (...)
	{
		db.connection.rollback();
		throw;
	}
}
