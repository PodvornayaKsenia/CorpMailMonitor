#include <QRegularExpression>
#include "JournalPage.h"
#include "UiControls.h"
#include "MailAnalyzer.h"
#include "Validation.h"
#include <QComboBox>
#include <QCoreApplication>
#include <QFileDialog>
#include <QJsonArray>
#include <QPlainTextEdit>
#include <QTabWidget>

void JournalPage::Import(bool demo)
{
	QDialog dialog(this);
	dialog.setWindowTitle(demo ? "Загрузка демо" : "Импорт писем");
	QFormLayout form(&dialog);
	QComboBox person;
	QSqlQuery staff = db.Run("staff");
	while (staff.next())
	{
		if (staff.value(2).toString() == "Сотрудник" && staff.value(3).toString() != "Отключён")
			person.addItem(staff.value(1).toString(), staff.value(0));
	}
	if (!person.count())
		throw InputError("Сначала создайте сотрудника в разделе «Сотрудники».");
	form.addRow("Почта сотрудника", &person);
	DialogButtons(form, dialog, "Загрузить");
	if (dialog.exec() != QDialog::Accepted)
		return;

	QString file = QCoreApplication::applicationDirPath() + "/demo_mail.json";
	if (!demo)
		file = QFileDialog::getOpenFileName(this, "Выберите письма", "/backups", "JSON (*.json)");
	if (file.isEmpty())
		return;
	MailAnalyzer check(db);
	int count = check.Import(db, file, person.currentData().toString(), person.currentText());
	folder->setCurrentIndex(0);
	Reset();
	QMessageBox::information(this, "Импорт", QString("Добавлено писем — %1. Повторы пропущены.").arg(count));
}

void JournalPage::Settings()
{
	MailAnalyzer check(db);
	QDialog dialog(this);
	dialog.setWindowTitle("Правила проверки писем");
	dialog.resize(620, 420);
	QFormLayout form(&dialog);
	QTabWidget tabs;
	QStringList keys = {"incoming", "outgoing", "trusted", "blocked"};
	QStringList titles = {"Входящие", "Исходящие", "Доверенные сайты", "Спам"};
	QList<QPlainTextEdit*> editors;
	for (int i = 0; i < keys.size(); ++i)
	{
		QPlainTextEdit* editor = new QPlainTextEdit;
		QStringList lines;
		for (const QJsonValue& entry : check.settings[keys[i]].toArray())
			lines << entry.toString();
		editor->setPlainText(lines.join("\n"));
		editors << editor;
		tabs.addTab(editor, titles[i]);
	}
	form.addRow(new QLabel("Одна фраза, домен или адрес в строке. Изменения действуют при новом импорте."));
	form.addRow(&tabs);
	QLabel* error = ErrorLabel(form);
	DialogButtons(form, dialog);
	while (dialog.exec() == QDialog::Accepted)
	{
		try
		{
			for (int i = 0; i < keys.size(); ++i)
			{
				QStringList entries;
				for (QString line : editors[i]->toPlainText().split('\n'))
				{
					line = line.simplified().toLower();
					if (line.isEmpty())
						continue;
					if (line.size() > 200 || !line.contains(QRegularExpression("[а-яёa-z0-9]")))
						throw InputError("Проверьте длину и содержание строк.");
					if (keys[i] == "blocked")
						CheckFields(line, "Спам");
					if (keys[i] == "trusted")
						CheckFields("site@" + line, "Домен");
					entries << line;
				}
				entries.removeDuplicates();
				check.settings[keys[i]] = QJsonArray::fromStringList(entries);
			}
			check.Save(db);
			return;
		}
		catch (const InputError& problem)
		{
			error->setText(QString::fromUtf8(problem.what()));
		}
	}
}
