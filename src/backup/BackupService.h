#pragma once
#include "Database.h"

class BackupService
{
	public:
		explicit BackupService(Database& database);
		void Export(const QString& path, const QString& password);
		QString Read(const QString& path, const QString& password);
		QString Verify(const QString& data);
		void Restore(const QString& data, const QString& safetyPath, const QString& password);

	private:
		Database& db;
		void CheckAccess();
		static const int limit = 16*1024*1024;
};
