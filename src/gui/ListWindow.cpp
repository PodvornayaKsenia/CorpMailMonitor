#include "ListWindow.h"
#include "UiControls.h"
#include "DialogButtons.h"
#include <QLineEdit>
#include <QComboBox>
#include "MailEventStore.h"
#include <QHeaderView>
#include <QLabel>
#include <QSqlError>
#include <QTableWidget>

ListWindow::ListWindow(Database& database, QWidget* parent, const QString& title)
	: QWidget(parent), db(database)
{
	layout = new QVBoxLayout(this);
	layout->setContentsMargins(20,18,20,16);
	layout->setSpacing(12);
	heading = new QLabel(title);
	heading->setObjectName("pageTitle");
	heading->setTextFormat(Qt::PlainText);
	layout->addWidget(heading);
	table = new QTableWidget;
	table->setSelectionBehavior(QAbstractItemView::SelectRows);
	table->setSelectionMode(QAbstractItemView::SingleSelection);
	table->setEditTriggers(QAbstractItemView::NoEditTriggers);
	table->verticalHeader()->hide();
	table->horizontalHeader()->setMinimumSectionSize(38);
	table->horizontalHeader()->setDefaultAlignment(Qt::AlignLeft | Qt::AlignVCenter);
	table->setTextElideMode(Qt::ElideRight);
	table->setAlternatingRowColors(true);
	table->setShowGrid(false);
	layout->addWidget(table);

	QHBoxLayout* footer = new QHBoxLayout;
	layout->addLayout(footer);
	status = new QLabel;
	status->setWordWrap(true);
	status->setTextFormat(Qt::PlainText);
	footer->addWidget(status,1);
	previous = Button(footer,"Назад",[this]() { Move(-100); });
	next = Button(footer,"Далее",[this]() { Move(100); });
	Button(footer,"Обновить",[this]() { Move(0); });
}

void ListWindow::Guard(const function<void()>& action)
{
	try
	{
		action();
	}
	catch (const AppError& error)
	{
		status->setStyleSheet("color:#b42336");
		status->setText(QString::fromUtf8(error.what()));
	}
}

void ListWindow::SetHeading(const QString& title)
{
	heading->setText(title);
}

void ListWindow::Load(const QString& name, const QVariantMap& values)
{
	page = name;
	args = values;
	offset = 0;
	Move(0);
}

void ListWindow::Move(int step)
{
	offset = qMax(0,offset+step);
	Guard([this]() { Refresh(); });
}

void ListWindow::Refresh()
{
	table->clearSelection();
	table->setRowCount(0);
	status->clear();
	previous->setEnabled(offset>0);
	next->setEnabled(false);
	QStringList headers;
	if (page!="staff")
		args.insert("skip",offset);

	if (page=="queue" || page=="journal")
		headers = {"№","Отправитель","Получатель","Тема","Время (UTC)","Риск","Статус"};
	else if (page=="reportRows")
		headers = {"№","Отправитель","Получатель","Тема","Время (UTC)","Риск","Статус при создании"};
	else if (page=="reports")
		headers = {"№","Пользователь","С даты","По дату","Создан (UTC)","Дней","Отбор","Источник","Направление"};
	else if (page=="history")
		headers = {"№","Время (UTC)","Кто изменил","Поле","Было","Стало"};
	else if (page=="audit")
		headers = {"№","Исполнитель","Действие","Время (UTC)"};
	else
		headers = {"№","Учётная запись","Корпоративная почта","Роль","Доступ"};

	table->setColumnCount(headers.size());
	table->setHorizontalHeaderLabels(headers);
	QSqlQuery query = page=="journal" ? MailEventStore::Read(db,args) : db.Run(page,args);
	while (query.next())
	{
		int row = table->rowCount();
		if (row==100 && page!="staff")
		{
			next->setEnabled(true);
			break;
		}
		table->insertRow(row);
		QString numberText = QString::number(offset + row + 1);
		QTableWidgetItem* number = new QTableWidgetItem(numberText);
		number->setData(Qt::UserRole+4,query.value(0));
		table->setItem(row,0,number);
		for (int col=1; col<headers.size(); ++col)
		{
			QString value = query.value(page=="staff" ? col-1 : col).toString();
			QTableWidgetItem* item = new QTableWidgetItem(value);
			item->setToolTip(value.toHtmlEscaped());
			table->setItem(row,col,item);
			if ((page=="journal" || page=="queue" || page=="reportRows") && col==5 && !value.isEmpty())
			{
				int score = value.toInt();
				item->setText({});
				item->setData(Qt::UserRole,score);
				QLabel* badge = new QLabel(value);
				badge->setAlignment(Qt::AlignCenter);
				badge->setStyleSheet(RiskStyle(score));
				badge->setAttribute(Qt::WA_TransparentForMouseEvents);
				QWidget* cell = new QWidget;
				cell->setToolTip(value+" баллов · "+RiskLevel(score));
				cell->setAttribute(Qt::WA_TransparentForMouseEvents);
				QHBoxLayout* inset = new QHBoxLayout(cell);
				inset->setContentsMargins(5,3,5,3);
				inset->addWidget(badge);
				table->setCellWidget(row,col,cell);
			}
		}
		if (page=="journal")
		{
			for (int i=0; i<4; ++i)
				number->setData(Qt::UserRole+i,query.value(7+i));
			number->setData(Qt::UserRole + 5, query.value(11));
			number->setData(Qt::UserRole + 6, query.value(12));
		}
		if (page == "queue")
		{
			number->setData(Qt::UserRole + 5, query.value(7));
			number->setData(Qt::UserRole + 7, query.value(8));
			number->setData(Qt::UserRole + 8, query.value(9));
		}
	}
	if (query.lastError().isValid())
	{
		table->setRowCount(0);
		throw DatabaseError("Ошибка чтения результата.");
	}
	QHeaderView* header = table->horizontalHeader();
	header->setSectionResizeMode(QHeaderView::Interactive);
	table->resizeColumnsToContents();
	header->setSectionResizeMode(0,QHeaderView::Fixed);
	table->setColumnWidth(0, page == "reports" ? qMax(42, table->columnWidth(0)) : 42);
	int subject = headers.indexOf("Тема");
	if (page=="history")
	{
		header->setSectionResizeMode(4,QHeaderView::Stretch);
		header->setSectionResizeMode(5,QHeaderView::Stretch);
	}
	else if (subject >= 0)
	{
		header->setSectionResizeMode(subject,QHeaderView::Stretch);
		for (int col=1; col<subject; ++col)
			table->setColumnWidth(col,qBound(105,table->columnWidth(col),190));
	}
	else
		header->setSectionResizeMode(headers.size()-1,QHeaderView::Stretch);

	if (page=="journal" || page=="queue" || page=="reportRows")
	{
		header->setSectionResizeMode(5,QHeaderView::Fixed);
		table->setColumnWidth(5,76);
		table->verticalHeader()->setDefaultSectionSize(34);
	}
	status->setStyleSheet("");
	status->setText(table->rowCount() ? QString("Строки %1–%2").arg(offset+1).arg(offset+table->rowCount()) : "Записей не найдено");
	previous->setVisible(offset>0);
	next->setVisible(next->isEnabled());
}

int ListWindow::Selected() const
{
	if (table->currentRow()<0 || table->selectedItems().isEmpty())
		throw InputError("Выберите строку в таблице.");
	return table->currentRow();
}

QString ListWindow::Cell(int row, int column) const
{
	return table->item(row,column)->text();
}

QString ListWindow::Key(int row) const
{
	return table->item(row,0)->data(Qt::UserRole+4).toString();
}

QString ListWindow::Description(int row) const
{
	QString subject = Cell(row,3);
	if (subject.isEmpty())
		subject = "Без темы";
	return "«"+subject+"»\nПолучатель — "+Cell(row,2)+"\nВремя (UTC) — "+Cell(row,4);
}


QString ListWindow::RiskLevel(int score)
{
	if (score == 0)
		return "Нет признаков";
	if (score>=80)
		return "Высокий";
	if (score>=40)
		return "Средний риск";
	return "Низкий";
}

QString ListWindow::RiskStyle(int score)
{
	QString colors = "color:#165841; background:#dcf4e7;";
	if (score>=80)
		colors = "color:#96283d; background:#ffe0e7;";
	else if (score>=40)
		colors = "color:#774214; background:#fff0d4;";
	return colors+" border-radius:5px; padding:2px 6px;";
}

void ListWindow::AddStaffActions()
{
	QHBoxLayout* actions = new QHBoxLayout;
	layout->insertLayout(1, actions);

	Button(actions, "Добавить сотрудника", [this]() {
		QDialog dialog(this);
		dialog.setWindowTitle("Новая учётная запись сотрудника");
		QFormLayout form(&dialog);
		QLineEdit login, email, password;
		QComboBox role;
		role.addItem("Сотрудник", "employee");
		role.addItem("Специалист ИБ", "security");
		form.addRow("Роль", &role);
		login.setMaxLength(31);
		email.setMaxLength(254);
		password.setMaxLength(128);
		password.setEchoMode(QLineEdit::Password);
		login.setPlaceholderText("Например, employee3");
		email.setPlaceholderText("employee3@example.com");
		password.setPlaceholderText("От 12 до 128 символов");
		form.addRow("Логин", &login);
		form.addRow("Корпоративная почта", &email);
		form.addRow("Стартовый пароль", &password);
		QLabel* error = ErrorLabel(form);
		DialogButtons(form, dialog, "Создать");

		while (dialog.exec() == QDialog::Accepted)
		{
			try
			{
				db.CreateUser(login.text().trimmed(), email.text().trimmed(),
					role.currentData().toString(), password.text());
				Load("staff");
				return;
			}
			catch (const AppError& problem)
			{
				error->setText(QString::fromUtf8(problem.what()));
			}
		}
	})->setObjectName("primary");

	Button(actions, "Отключить вход", [this]() {
		Guard([this]() {
			QString login = Key(Selected());
			if (Confirm(this, "Запретить новые входы для «" + login + "»?", "Отключить"))
			{
				db.Run("disableUser", {{"login", login}});
				Load("staff");
			}
		});
	});
	actions->addStretch();
}
