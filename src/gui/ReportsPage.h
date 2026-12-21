#pragma once
#include "TablePage.h"
#include <QJsonObject>
#include <QJsonArray>
#include <QStackedLayout>

class ReportsPage : public TablePage
{
	public:
		ReportsPage(Database& database, QWidget* parent);

		void Reload();

	private:
		TablePage* details;
		QStackedLayout* pages;
		QLabel* totals;
		QLabel* message;
		QJsonObject summary;
		bool imported = false;
		QString reportKey;
		QJsonArray ReportRows() const;
		void ExportReport();
		void ImportReport();
		void SaveReport();
		void OpenReport(const QString& key);
		void CompareReports();
};
