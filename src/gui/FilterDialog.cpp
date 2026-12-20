#include "JournalPage.h"
#include "UiControls.h"
#include "Validation.h"
#include <QCheckBox>
#include <QComboBox>
#include <QDateEdit>
#include <QGridLayout>
#include <QLabel>
#include <QLineEdit>

void JournalPage::BuildFilters()
{
	filters = new QWidget;
	filters->setObjectName("filters");
	QGridLayout* fields = new QGridLayout(filters);
	address = new QLineEdit;
	address->setPlaceholderText(db.security ? "Адрес отправителя" : "Адрес собеседника");
	risk = new QComboBox;
	risk->addItems({"Любой риск","От 40 баллов","От 80 баллов"});
	domain = new QComboBox;
	domain->addItems({"Любой домен","Внешний","Внутренний"});
	sort = new QComboBox;
	sort->addItems({"По времени","По риску"});
	order = new QComboBox;
	order->addItems({"По возрастанию","По убыванию"});
	fields->addWidget(address,0,0,1,2);
	fields->addWidget(risk,0,2);
	fields->addWidget(domain,0,3);
	fields->addWidget(sort,1,0);
	fields->addWidget(order,1,1);
	period = new QCheckBox("Только за выбранный период");
	period->setToolTip("Даты отправки считаются по UTC.");
	first = new QDateEdit;
	last = new QDateEdit;
	for (QDateEdit* field : {first,last})
	{
		field->setCalendarPopup(true);
		field->setDisplayFormat("dd.MM.yyyy");
		field->setDateRange(QDate(2000,1,1),QDate(2100,12,31));
	}
	first->setToolTip("С даты");
	last->setToolTip("По дату включительно");
	fields->addWidget(period,1,2,1,2);
	QWidget* dateFields = new QWidget;
	QHBoxLayout* dates = new QHBoxLayout(dateFields);
	dates->setContentsMargins(0,0,0,0);
	dates->addWidget(new QLabel("С"));
	dates->addWidget(first);
	dates->addWidget(new QLabel("По"));
	dates->addWidget(last);
	dates->addStretch();
	fields->addWidget(dateFields,2,0,1,4);
	dateFields->hide();
	connect(period,&QCheckBox::toggled,dateFields,&QWidget::setVisible);

	QHBoxLayout* actions = new QHBoxLayout;
	filterError = new QLabel;
	filterError->setStyleSheet("color:#b42336");
	filterError->setTextFormat(Qt::PlainText);
	filterError->setWordWrap(true);
	actions->addWidget(filterError,1);
	Button(actions,"Сбросить всё",[this]() { Reset(); });
	Button(actions,"Применить",[this]() { ApplyFilters(); });
	fields->addLayout(actions,3,0,1,4);
	layout->insertWidget(2,filters);
	filters->hide();
}

void JournalPage::Reset()
{
	subject->clear();
	address->clear();
	risk->setCurrentIndex(0);
	domain->setCurrentIndex(0);
	sort->setCurrentIndex(0);
	order->setCurrentIndex(1);
	period->setChecked(false);
	first->setDate(QDateTime::currentDateTimeUtc().date());
	last->setDate(first->date());
	ApplyFilters();
}

void JournalPage::Search()
{
	filter["folder"] = folder->currentData();
	filter["subject"] = subject->text().trimmed().isEmpty() ? QStringLiteral("") : subject->text().trimmed();
	Load("journal",filter);
}

void JournalPage::ApplyFilters()
{
	QString text = address->text().trimmed();
	filterError->clear();
	try
	{
		if (!text.isEmpty())
			CheckFields(text,"Фильтр");
		if (period->isChecked() && first->date()>last->date())
			throw InputError("Проверьте границы периода.");
	}
	catch (const InputError& error)
	{
		filterError->setText(QString::fromUtf8(error.what()));
		return;
	}
	filter["address"] = text.isEmpty() ? QStringLiteral("") : text;
	filter["domain"] = domain->currentIndex();
	filter["minimum"] = risk->currentIndex()*40;
	filter["sort"] = sort->currentIndex()+1;
	filter["reverse"] = order->currentIndex()==1;
	filter["first"] = period->isChecked() ? first->date().toString(Qt::ISODate) : "2000-01-01";
	filter["last"] = period->isChecked() ? last->date().toString(Qt::ISODate) : "2100-12-31";
	Search();
}
