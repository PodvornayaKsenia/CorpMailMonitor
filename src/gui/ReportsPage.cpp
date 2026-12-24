#include "ReportsPage.h"
#include "ReportStore.h"
#include "UiControls.h"
#include <QComboBox>
#include <QDateEdit>
#include <QDir>
#include <QFileDialog>
#include <QFile>
#include <QJsonDocument>
#include <QSaveFile>
#include <QSqlError>
#include <QTableWidget>

static const int reportLimit = 4 * 1024 * 1024;

ReportsPage::ReportsPage(Database& database, QWidget* parent)
	: TablePage(database, parent, "Сохранённые отчёты")
{
	QHBoxLayout* actions = new QHBoxLayout;
	layout->insertLayout(1, actions);
	Button(actions, "Сформировать отчёт", [this]() {
		Guard([this]() { SaveReport(); });
	})->setObjectName("primary");
	Button(actions, "Открыть сохранённый", [this]() {
		Guard([this]() { OpenReport(Key(Selected())); });
	});
	Button(actions, "Сравнить отчёты", [this]() {
		Guard([this]() { CompareReports(); });
	});
	Button(actions, "Импортировать JSON", [this]() {
		Guard([this]() { ImportReport(); });
	});
	actions->addStretch();

	QWidget* list = new QWidget;
	list->setLayout(layout);
	pages = new QStackedLayout(this);
	pages->addWidget(list);

	QWidget* report = new QWidget;
	pages->addWidget(report);
	QVBoxLayout* box = new QVBoxLayout(report);
	QHBoxLayout* buttons = new QHBoxLayout;
	box->addLayout(buttons);
	Button(buttons, "К списку отчётов", [this]() {
		pages->setCurrentIndex(0);
	});
	buttons->addStretch();
	Button(buttons, "Экспортировать JSON", [this]() {
		Guard([this]() { ExportReport(); });
	})->setObjectName("primary");

	totals = new QLabel;
	totals->setWordWrap(true);
	totals->setStyleSheet("background:#f0e9fa; color:#482977; padding:12px; border-radius:6px;");
	totals->setSizePolicy(QSizePolicy::Preferred, QSizePolicy::Fixed);
	box->addWidget(totals);
	message = new QLabel;
	message->setTextFormat(Qt::PlainText);
	message->setWordWrap(true);
	message->setAlignment(Qt::AlignLeft | Qt::AlignTop);
	box->addWidget(message);
	details = new TablePage(db, report, "Содержимое отчёта");
	box->addWidget(details, 1);
}

void ReportsPage::Reload()
{
	pages->setCurrentIndex(0);
	Load("reports");
}

void ReportsPage::OpenReport(const QString& key)
{
	QSqlQuery data = db.Run("reportSummary", {{"key", key}});
	if (!data.next())
		throw InputError("Отчёт недоступен. Обнови список.");

	summary = {
		{"from", data.value(0).toString()},
		{"to", data.value(1).toString()},
		{"selection", data.value(2).toString()},
		{"direction", data.value(8).toString()},
		{"total", data.value(3).toInt()},
		{"low", data.value(4).toInt()},
		{"review", data.value(5).toInt()},
		{"high", data.value(6).toInt()}
	};

	QString first = QDate::fromString(summary["from"].toString(), Qt::ISODate).toString("dd.MM.yyyy");
	QString last = QDate::fromString(summary["to"].toString(), Qt::ISODate).toString("dd.MM.yyyy");
	details->SetHeading("Отчёт за " + first + " — " + last);
	totals->setText(QString("%1   ·   Всего писем %2   ·   Низкий риск %3   ·   Средний риск %4   ·   Высокий риск %5")
		.arg(summary["direction"].toString() + " · " + summary["selection"].toString())
		.arg(summary["total"].toInt())
		.arg(summary["low"].toInt())
		.arg(summary["review"].toInt())
		.arg(summary["high"].toInt()));
	message->setStyleSheet("");
	imported = data.value(7).toBool();
	reportKey = key;
	bool hasRows = !imported || data.value(9).toBool();
	details->setVisible(hasRows);
	if (!hasRows)
		message->setText("Сводка за " + first + " — " + last
			+ ". В старом файле нет списка писем. Подлинность данных не подтверждена.");
	else
	{
		if (imported)
			message->setText("Отчёт загружен из JSON. Подлинность данных не подтверждена.");
		else
			message->setText("В JSON сохраняются строки отчёта без текста писем и вложений.");
		details->Load("reportRows", {{"key", key}});
	}
	pages->setCurrentIndex(1);
}

QJsonArray ReportsPage::ReportRows() const
{
	QJsonArray rows;
	int total = summary["total"].toInt();
	if (total > 10000)
		throw InputError("В отчёте больше 10 000 писем. Выберите меньший период.");

	while (rows.size() < total)
	{
		int offset = rows.size();
		QSqlQuery data = db.Run("reportRows", {{"key", reportKey}, {"skip", offset}});
		while (rows.size() - offset < 100 && data.next())
		{
			QJsonObject row;
			row["sender"] = data.value(1).toString();
			row["recipient"] = data.value(2).toString();
			row["subject"] = data.value(3).toString();
			row["sent"] = data.value(7).toString();
			row["risk"] = data.value(5).toInt();
			row["state"] = data.value(6).toString();
			rows.append(row);
		}
		if (data.lastError().isValid() || rows.size() == offset || rows.size() > total)
			throw InputError("Не удалось получить все строки. Откройте отчёт заново.");
	}
	return rows;
}

void ReportsPage::ExportReport()
{
	QJsonObject report = summary;
	if (!details->isHidden())
		report["rows"] = ReportRows();

	QByteArray bytes = QJsonDocument(report).toJson(QJsonDocument::Compact);
	if (bytes.size() > reportLimit)
		throw InputError("Размер отчёта превышает 4 МиБ. Выберите меньший период.");

	QString folder = qEnvironmentVariable("BACKUP_DIR", QDir::homePath());
	QString name = "report-" + summary["from"].toString() + "-" + summary["to"].toString() + ".json";
	QString path = QFileDialog::getSaveFileName(this, "Сохранить отчёт", folder + "/" + name,
		"Отчёты JSON (*.json)", nullptr, QFileDialog::DontConfirmOverwrite | QFileDialog::DontUseNativeDialog);
	if (path.isEmpty())
		return;
	if (!path.endsWith(".json", Qt::CaseInsensitive))
		path += ".json";
	if (QFileInfo(path).dir().canonicalPath() != QDir(folder).canonicalPath())
		throw InputError("Сохраните отчёт в папке " + folder);
	if (QFileInfo::exists(path) || QFileInfo(path).isSymLink())
		throw InputError("Файл с таким именем уже существует. Выберите другое имя.");

	QSaveFile file(path);

	if (!file.open(QIODevice::WriteOnly)
		|| !file.setPermissions(QFileDevice::ReadOwner | QFileDevice::WriteOwner)
		|| file.write(bytes) != bytes.size() || !file.commit())
	{
		message->setStyleSheet("color:#b42336");
		message->setText("Не удалось сохранить файл. Проверь доступ к папке.");
		return;
	}

	message->setStyleSheet("color:#165841");
	message->setText("Файл сохранён в " + path
		+ (imported ? ". Источник: импорт JSON, подлинность не подтверждена." : ""));
}

void ReportsPage::ImportReport()
{
	QString folder = qEnvironmentVariable("BACKUP_DIR", QDir::homePath());
	QString path = QFileDialog::getOpenFileName(this, "Импорт отчёта", folder, "Отчёты JSON (*.json)");
	if (path.isEmpty())
		return;

	QFile file(path);
	if (!file.open(QIODevice::ReadOnly))
		throw InputError("Не удалось открыть файл отчёта.");

	QByteArray bytes = file.read(reportLimit + 1);
	if (file.error() != QFileDevice::NoError || bytes.size() > reportLimit)
		throw InputError("Не удалось прочитать файл. Размер отчёта должен быть не более 4 МиБ.");

	QJsonParseError error;
	QJsonDocument document = QJsonDocument::fromJson(bytes, &error);
	if (error.error != QJsonParseError::NoError || !document.isObject())
		throw InputError("Неверный формат JSON.");

	QSqlQuery result = db.Run("importReport", {{"data", QString::fromUtf8(document.toJson(QJsonDocument::Compact))}});
	if (!result.next())
		throw DatabaseError("Не удалось прочитать результат импорта.");

	QString key = result.value(0).toString();
	Load("reports");
	OpenReport(key);
}

void ReportsPage::SaveReport()
{
	QDialog dialog(this);
	dialog.setWindowTitle("Формирование отчёта");
	QFormLayout form(&dialog);
	QDateEdit first, last;
	for (QDateEdit* field : {&first, &last})
	{
		field->setDateRange(QDate(2000, 1, 1), QDate(2100, 12, 31));
		field->setDate(QDateTime::currentDateTimeUtc().date());
		field->setCalendarPopup(true);
		field->setDisplayFormat("dd.MM.yyyy");
	}
	QComboBox direction, mode, orderBy;
	direction.addItems({"Все направления", "Входящие", "Исходящие"});
	QStringList filters = {"Все письма", "Средний риск", "Высокий риск", "Спам", "Карантин", "На проверке", "Отклонённые"};
	connect(&direction, &QComboBox::currentIndexChanged, &dialog, [&](int index) {
		mode.clear();
		for (int i = 0; i < filters.size(); ++i)
		{
			if ((index == 2 && (i == 3 || i == 4)) || (index == 1 && i == 5))
				continue;
			mode.addItem(filters[i], i);
		}
	});
	direction.setCurrentIndex(1);
	direction.setCurrentIndex(0);
	form.addRow("Направление", &direction);
	orderBy.addItems({"По времени", "По убыванию риска"});
	form.addRow("Отбор", &mode);
	form.addRow("Порядок", &orderBy);
	form.addRow("С даты, UTC", &first);
	form.addRow("По дату включительно, UTC", &last);
	QLabel* error = ErrorLabel(form);
	DialogButtons(form, dialog);
	while (dialog.exec() == QDialog::Accepted)
	{
		if (first.date()>last.date())
		{
			error->setText("Начало периода позже окончания.");
			continue;
		}
		QSqlQuery result = ReportStore::Save(
			db, first.date(), last.date(), mode.currentData().toInt(), orderBy.currentIndex() == 1,
			direction.currentText()
		);
		if (!result.next())
			throw DatabaseError("Не удалось прочитать результат сохранения.");
		QString key = result.value(0).toString();
		Load("reports");
		for (int row = 0; row < table->rowCount(); ++row)
		{
			if (Key(row) == key)
				table->selectRow(row);
		}
		OpenReport(key);
		return;
	}
}

static QString Difference(int count)
{
	if (count > 0)
		return "+" + QString::number(count);
	return QString::number(count);
}

void ReportsPage::CompareReports()
{
	int row = Selected();
	if (Cell(row, 7) == "Импорт JSON")
		throw InputError("Импортированные отчёты нельзя сравнивать: версия правил оценки риска неизвестна.");
	QString first = Key(row);
	QDialog dialog(this);
	dialog.setWindowTitle("Сравнение отчётов");
	QFormLayout form(&dialog);
	QComboBox second;
	QSqlQuery choices = db.Run("compatibleReports", {{"key", first}});
	while (choices.next())
	{
		QString text = choices.value(1).toString() + " — " + choices.value(2).toString();
		text += " · " + choices.value(4).toString() + " · создан " + choices.value(3).toString();
		second.addItem(text, choices.value(0));
	}

	if (choices.lastError().isValid())
		throw DatabaseError("Не удалось прочитать список отчётов.");

	QString filter = Cell(row, 8) + " · " + Cell(row, 6) + " · дней в периоде " + Cell(row, 5);
	if (second.count() == 0)
		throw InputError(filter + ". Нет совместимого отчёта. Нужны одинаковые направление, отбор, число дней и единые правила проверки. Старые и смешанные оценки не сравниваются.");

	form.addRow("Выбранный отчёт", new QLabel(Cell(row, 2) + " — " + Cell(row, 3)));
	form.addRow("Отбор", new QLabel(filter));
	form.addRow("Подходящие отчёты", &second);
	form.addRow(new QLabel("Совпадают направление, отбор, число дней и правила оценки риска."));
	DialogButtons(form, dialog, "Сравнить");
	if (dialog.exec() != QDialog::Accepted)
		return;

	QSqlQuery rows = ReportStore::Compare(db, first, second.currentData().toString());
	QStringList lines;
	int total[2] = {};
	int high[2] = {};
	int index = 0;
	bool all = false;
	while (rows.next())
	{
		all = rows.value(1).toInt() == 0;
		if (index >= 2)
			throw InputError("Ожидалось два отчёта.");

		total[index] = rows.value(2).toInt();
		high[index] = rows.value(3).toInt();
		QString line = rows.value(0).toString();
		line += " · писем " + QString::number(total[index]);
		if (all)
			line += " · высокий риск " + QString::number(high[index]);
		lines << line;
		++index;
	}
	if (rows.lastError().isValid() || lines.size() != 2)
		throw InputError("Отчёты недоступны. Обнови список.");

	QString change = "Второй период минус первый · писем " + Difference(total[1] - total[0]);
	if (all)
		change += " · высокий риск " + Difference(high[1] - high[0]);
	QMessageBox::information(this, "Сравнение отчётов",
		filter + "\n\n" + lines.join("\n") + "\n\n" + change);
}
