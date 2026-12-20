#pragma once
#include "Database.h"
#include <QWidget>
#include <functional>

class QVBoxLayout;
class QTableWidget;
class QLabel;
class QPushButton;

class ListWindow : public QWidget
{
	public:
		ListWindow(Database& database, QWidget* parent, const QString& title);
		void SetHeading(const QString& title);
		void AddStaffActions();
		void Load(const QString& name, const QVariantMap& values = {});

	protected:
		Database& db;
		QVBoxLayout* layout;
		QLabel* heading;
		QTableWidget* table;
		QLabel* status;
		void Guard(const function<void()>& action);
		void Refresh();
		QJsonObject Letter(int row) const;
		void OpenLetter();
		int Selected() const;
		QString Cell(int row, int column) const;
		QString Key(int row) const;
		static QString RiskLevel(int score);
		static QString RiskStyle(int score);
		QString Description(int row) const;

	private:
		QPushButton* previous;
		QPushButton* next;
		int offset = 0;
		QString page;
		QVariantMap args;
		void Move(int step);
};
