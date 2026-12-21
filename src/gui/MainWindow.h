#pragma once
#include "Database.h"
#include <QWidget>
#include <functional>

class QButtonGroup;
class QStackedWidget;
class QVBoxLayout;

class MainWindow : public QWidget
{
	public:
		explicit MainWindow(Database& database);
		bool SwitchUserRequested() const;

	private:
		bool switchUser = false;
		QButtonGroup* sections;
		QStackedWidget* pages;
		QVBoxLayout* menu;
		void AddPage(const QString& title, QWidget* page, const function<void()>& reload = {});
};
