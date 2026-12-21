#include "ListWindow.h"
#include "UiControls.h"
#include "DialogButtons.h"
#include <QTableWidget>
#include <QJsonDocument>
#include <QJsonArray>
#include <QJsonObject>
#include <QPlainTextEdit>
#include <QListWidget>
#include <QUrl>

QJsonObject ListWindow::Letter(int row) const
{
	QByteArray data = table->item(row, 0)->data(Qt::UserRole + 5).toByteArray();
	return QJsonDocument::fromJson(data).object();
}

void ListWindow::OpenLetter()
{
	int row = Selected();
	QJsonObject letter = Letter(row);
	QDialog dialog(this);
	dialog.setWindowTitle("Письмо");
	dialog.resize(620, 420);
	QVBoxLayout box(&dialog);
	QPlainTextEdit text;
	text.setReadOnly(true);
	QStringList lines = {
		"От кого — " + Cell(row, 1),
		"Кому — " + Cell(row, 2),
		"Тема — " + Cell(row, 3),
		"Статус — " + Cell(row, 6)
	};
	QString reviewer = table->item(row, 0)->data(Qt::UserRole + 6).toString();
	if (!reviewer.isEmpty())
		lines << "Решение принял — " + reviewer;
	if (!letter.isEmpty())
	{
		lines << (letter["manual"].toBool() ? "Источник — ручная регистрация" : "Источник — импорт JSON");
		lines << "" << letter["body"].toString();
		for (const QJsonValue& name : letter["files"].toArray())
			lines << "Вложение — " + name.toString();
		lines << "" << "Риск — " + QString::number(letter["risk"].toInt());
		lines << letter["reasons"].toString();
	}
	text.setPlainText(lines.join("\n"));
	box.addWidget(&text);
	QListWidget links;
	for (const QJsonValue& address : letter["links"].toArray())
	{
		QListWidgetItem* item = new QListWidgetItem(address.toString(), &links);
		QString host = QUrl(address.toString()).host();
		item->setData(Qt::UserRole, letter["trusted"].toArray().contains(host));
	}
	if (links.count())
	{
		box.addWidget(new QLabel("Ссылки · нажмите для проверки адреса"));
		box.addWidget(&links);
		links.setMaximumHeight(90);
		connect(&links, &QListWidget::itemClicked, &dialog, [&dialog](QListWidgetItem* item) {
			QUrl address(item->text());
			QString host = address.host();
			bool trusted = item->data(Qt::UserRole).toBool();
			QString message = trusted ? "Домен был в доверенном списке при проверке." :
				"Внимание! При проверке домен отсутствовал в доверенном списке.";
			QMessageBox info(trusted ? QMessageBox::Information : QMessageBox::Warning,
				"Проверка ссылки", "", QMessageBox::Ok, &dialog);
			info.setTextFormat(Qt::PlainText);
			info.setText(message + "\n" + host + "\n" + address.toString());
			info.exec();
		});
	}
	Button(&box, "Закрыть", [&dialog]() { dialog.close(); });
	dialog.exec();
}
