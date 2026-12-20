#pragma once
#include "ListWindow.h"
#include <QJsonObject>
#include <QStackedLayout>

class ReportsWindow : public ListWindow
{
	public:
		ReportsWindow(Database& database, QWidget* parent);

		void Reload();

	private:
		ListWindow* details;
		QStackedLayout* pages;
		QLabel* totals;
		QLabel* message;
		QJsonObject summary;
		void ExportReport();
		void ImportReport();
		void SaveReport();
		void OpenReport(const QString& key);
		void CompareReports();
};
