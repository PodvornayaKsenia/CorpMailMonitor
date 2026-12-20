#include "JournalPage.h"
#include "UiControls.h"
#include "MailEventStore.h"
#include <QJsonObject>
#include <QSqlError>
#include "Validation.h"
#include <QComboBox>
#include <QDateEdit>
#include <QTimeEdit>
#include <QStyledItemDelegate>
#include <QDialog>
#include <QFormLayout>
#include <QLabel>
#include <QLineEdit>
#include <QPushButton>
#include <QTableWidget>
#include <QTimeZone>
#include <QVBoxLayout>

using namespace std;

#include "DialogButtons.h"

class SentTimeDelegate : public QStyledItemDelegate
{
	public:
		explicit SentTimeDelegate(QObject* parent) : QStyledItemDelegate(parent) {}

		QString displayText(const QVariant& value, const QLocale&) const override
		{
			return value.toString().left(16);
		}
};

JournalPage::JournalPage(Database& database, QWidget* parent)
	: ListWindow(database,parent,"Почтовые события")
{
	table->setItemDelegateForColumn(4,new SentTimeDelegate(table));
	QHBoxLayout* title = new QHBoxLayout;
	layout->removeWidget(heading);
	title->addWidget(heading,1);
	if (db.admin)
	{
		Button(title, "Правила", [this]() { Guard([this]() { Settings(); }); });
		Button(title, "Импорт JSON", [this]() { Guard([this]() { Import(false); }); });
		Button(title, "Загрузить демо", [this]() { Guard([this]() { Import(true); }); })->setObjectName("primary");
	}
	if (db.security)
		Button(title, "Добавить событие", [this]() { Guard([this]() { Entry(false, this); }); });
	layout->insertLayout(0,title);

	QHBoxLayout* search = new QHBoxLayout;
	folder = new QComboBox;
	if (db.security)
	{
		folder->addItem("Все письма", "all");
		folder->addItem("Только с риском", "risk");
	}
	folder->addItem("Входящие", "in");
	folder->addItem("Исходящие", "out");
	folder->addItem("Спам", "spam");
	search->addWidget(folder);
	connect(folder, &QComboBox::currentIndexChanged, this, [this]() { Search(); });
	connect(table, &QTableWidget::cellDoubleClicked, this, [this]() {
		Guard([this]() { OpenLetter(); });
	});
	subject = new QLineEdit;
	subject->setPlaceholderText("Тема письма или её часть");
	subject->setClearButtonEnabled(true);
	search->addWidget(subject,1);
	connect(subject,&QLineEdit::returnPressed,this,&JournalPage::Search);
	connect(subject, &QLineEdit::textEdited, this, [this](const QString& text) {
	if (text.trimmed().isEmpty() && !filter.value("subject").toString().isEmpty())
		Search();
	});
	Button(search,"Найти",[this]() { Search(); });
	QPushButton* toggle = Button(search,"Фильтры",[this]() {
		filters->setVisible(filters->isHidden());
	});
	toggle->setCheckable(true);
	layout->insertLayout(1,search);
	BuildFilters();

	QWidget* details = new QWidget;
	details->setObjectName("details");
	QVBoxLayout* box = new QVBoxLayout(details);
	QHBoxLayout* summary = new QHBoxLayout;
	summary->addWidget(new QLabel("Оценка риска"));
	riskSummary = new QLabel;
	riskSummary->setTextFormat(Qt::PlainText);
	summary->addWidget(riskSummary);
	summary->addStretch();
	Button(summary, "Открыть", [this]() { Guard([this]() { OpenLetter(); }); });
	if (db.security)
		Button(summary,"История",[this]() { Guard([this]() { ShowHistory(); }); });
	edit = Button(summary,"Изменить",[this]() { Guard([this]() { Entry(true,this); }); });
	remove = Button(summary,"Удалить",[this]() { Guard([this]() { Remove(); }); });
	edit->setVisible(db.security);
	remove->setVisible(db.security);
	box->addLayout(summary);
	riskReasons = new QLabel;
	riskReasons->setTextFormat(Qt::PlainText);
	riskReasons->setWordWrap(true);
	box->addWidget(riskReasons);
	layout->insertWidget(layout->count()-1,details);
	
	connect(table,&QTableWidget::itemSelectionChanged,this,&JournalPage::ShowRisk);
	ShowRisk();
	Reset();
}

void JournalPage::Reload()
{
	Guard([this]() { Refresh(); });
}

void JournalPage::Entry(bool editing, QWidget* parent)
{
	int row = editing ? Selected() : -1;
	QDialog dialog(parent);
	dialog.setMinimumWidth(420);
	dialog.setWindowTitle(editing ? "Изменение события" : "Добавить событие");
	QFormLayout form(&dialog);
	QLineEdit recipient,subject;
	QDateEdit day;
	day.setDateRange(QDate(2000,1,1),QDate(2100,12,31));
	day.setDisplayFormat("dd.MM.yyyy");
	day.setCalendarPopup(true);
	QTimeEdit time;
	time.setDisplayFormat("HH:mm");
	QDateTime now = QDateTime::currentDateTimeUtc();
	day.setDate(now.date());
	time.setTime(QTime(now.time().hour(),now.time().minute()));
	QDate originalDay;
	QTime originalMinute;
	QString originalTimestamp;
	QComboBox author;
	if (!editing)
	{
		QSqlQuery staff = db.Run("staff");
		while (staff.next())
			author.addItem(staff.value(1).toString(),staff.value(0));
		if (staff.lastError().isValid() || !author.count())
			throw DatabaseError("Не удалось получить список отправителей.");
		form.addRow("Отправитель",&author);
	}
	QVariantMap args;
	if (editing)
	{
		args.insert("key",Key(row));
		args.insert("version",table->item(row,0)->data(Qt::UserRole));
		recipient.setText(Cell(row,2));
		subject.setText(Cell(row,3));
		QString timestamp = Cell(row,4);
		QString clock = timestamp.section(' ',1,1);
		originalDay = QDate::fromString(timestamp.section(' ',0,0),"dd.MM.yyyy");
		originalMinute = QTime::fromString(clock.left(5),"HH:mm");
		if (!originalDay.isValid() || !originalMinute.isValid())
			throw InputError("Не удалось прочитать время отправки.");
		originalTimestamp = originalDay.toString(Qt::ISODate)+"T"+clock+"Z";
		day.setDate(originalDay);
		time.setTime(originalMinute);
	}
	form.addRow("Получатель",&recipient);
	form.addRow("Тема",&subject);
	form.addRow("Дата отправки",&day);
	form.addRow("Время отправки (UTC)",&time);
	QLabel* message = ErrorLabel(form);
	DialogButtons(form,dialog);
	while (dialog.exec()==QDialog::Accepted)
	{
		try
		{
			CheckFields(recipient.text(), subject.text());
		}
		catch (const InputError& error)
		{
			message->setText(QString::fromUtf8(error.what()));
			continue;
		}
		args.insert("recipient",recipient.text());
		args.insert("subject",subject.text().trimmed().isEmpty() ? QStringLiteral("") : subject.text());
		QTime minute(time.time().hour(),time.time().minute());
		if (editing && day.date()==originalDay && minute==originalMinute)
			args.insert("sent",originalTimestamp);
		else
			args.insert("sent",QDateTime(day.date(),minute,QTimeZone::utc()).toString(Qt::ISODate));
		if (!editing)
			args.insert("author",author.currentData());
		if (editing && !Confirm(this,"Изменить событие?\n"+Description(row),"Изменить"))
			return;
		db.Run(editing ? "edit" : "add", args);
		Search();
		return;
	}
}

void JournalPage::Remove()
{
	int row = Selected();
	QString id = Key(row);
	if (!Confirm(this,"Удалить событие?\n"+Description(row),"Удалить"))
		return;
	MailEventStore::Remove(db,id,table->item(row,0)->data(Qt::UserRole));
	Search();
}

void JournalPage::ShowRisk()
{
	int row = table->currentRow();
	bool selected = row>=0 && !table->selectedItems().isEmpty() && table->item(row,5);
	bool manual = selected && Letter(row).isEmpty();
	edit->setEnabled(manual);
	remove->setEnabled(manual);
	if (!selected)
	{
		riskSummary->setStyleSheet("");
		riskSummary->setText("Выберите письмо");
		riskReasons->clear();
		return;
	}
	int score = table->item(row,5)->data(Qt::UserRole).toInt();
	QJsonObject letter = Letter(row);
	if (!letter.isEmpty())
	{
		riskSummary->setText(QString::number(score) + " баллов · " + RiskLevel(score));
		riskSummary->setStyleSheet(RiskStyle(score));
		QString reasons = letter["reasons"].toString();
		riskReasons->setText(reasons.isEmpty() ? "Признаков риска не обнаружено" : reasons.left(220));
		return;
	}
	bool external = table->item(row,0)->data(Qt::UserRole+1).toBool();
	int count = table->item(row,0)->data(Qt::UserRole+2).toInt();
	bool keyword = table->item(row,0)->data(Qt::UserRole+3).toBool();
	QStringList reasons;
	if (external)
		reasons << "Внешний получатель (+40)";
	if (external && count>0)
		reasons << QString("Внешних отправок за предыдущие 10 минут — %1 (+%2)").arg(count).arg(10*qMin(5,count));
	if (Cell(row,3).trimmed().isEmpty())
		reasons << "Пустая тема (+20)";
	if (external && keyword)
		reasons << "Ключевое слово в теме (+30)";
	if (reasons.isEmpty())
		reasons << "Признаков риска не обнаружено";

	riskSummary->setText(QString::number(score)+" баллов · "+RiskLevel(score));
	riskSummary->setStyleSheet(RiskStyle(score));
	riskReasons->setText(reasons.join(" · "));
}

void JournalPage::ShowHistory()
{
	int row = Selected();
	QDialog dialog(this);
	dialog.setWindowTitle("История изменений");
	dialog.resize(940, 470);

	QVBoxLayout box(&dialog);
	ListWindow history(db, &dialog, "История изменений письма");
	QLabel subjectLabel(Cell(row, 3));
	subjectLabel.setTextFormat(Qt::PlainText);
	subjectLabel.setWordWrap(true);
	box.addWidget(&subjectLabel);
	box.addWidget(&history);
	box.addWidget(new QLabel("Здесь видны изменения, сделанные после установки обновления."));
	history.Load("history", {{"key", Key(row)}});
	dialog.exec();
}
