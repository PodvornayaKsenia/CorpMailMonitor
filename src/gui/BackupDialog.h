#pragma once
#include "BackupService.h"
#include <QWidget>

class QLabel;

class BackupDialog : public QWidget
{
	public:
		BackupDialog(Database& database, QWidget* parent);

	private:
		BackupService service;
		QLabel* status;
		QString folder;
		void Run(bool exporting);
		void Import(const QString& data, QString filePassword);
		void View(const QString& data, const QString& password);
};
