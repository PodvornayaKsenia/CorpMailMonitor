#pragma once
#include "ListWindow.h"

class QCheckBox;
class QComboBox;
class QDateEdit;
class QLineEdit;

class JournalPage : public ListWindow
{
	public:
		JournalPage(Database& database, QWidget* parent);
		void Reload();

	private:
		QLineEdit* subject;
		QComboBox* folder;
		void Import(bool demo);
		void Settings();
		QWidget* filters;
		QLineEdit* address;
		QComboBox* risk;
		QComboBox* domain;
		QComboBox* sort;
		QComboBox* order;
		QCheckBox* period;
		QDateEdit* first;
		QDateEdit* last;
		QLabel* filterError;
		QLabel* riskSummary;
		QLabel* riskReasons;
		QPushButton* edit;
		QPushButton* remove;
		QVariantMap filter;
		void BuildFilters();
		void Reset();
		void Search();
		void ApplyFilters();
		void Entry(bool editing, QWidget* parent);
		void Remove();
		void ShowHistory();
		void ShowRisk();
};
