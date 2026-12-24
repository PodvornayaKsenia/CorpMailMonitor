#include "LoginDialog.h"
#include <QCheckBox>
#include <QMessageBox>
#include <QDialog>
#include <QTimer>
#include <QDeadlineTimer>
#include <QDialogButtonBox>
#include <QFormLayout>
#include <QLabel>
#include <QLineEdit>
#include <QPushButton>

bool Login(Database& db)
{
	bool first;
	QString initial;
	try
	{
		first = db.FirstRun();
		if (first && qEnvironmentVariableIsEmpty("INSTALL_TOKEN"))
			throw InputError("Система не настроена. Выполните make init для создания администратора.");
		if (!first && !qEnvironmentVariableIsEmpty("INSTALL_TOKEN"))
			throw InputError("Администратор уже создан. Используйте make run.");
	}
	catch (const AppError& problem)
	{
		QMessageBox::critical(nullptr, "Вход", QString::fromUtf8(problem.what()));
		return false;
	}

	QDialog dialog;
	dialog.setWindowTitle(first ? "Создание администратора ИБ" : "CorpMail Monitor — вход");
	dialog.setMinimumWidth(420);
	QFormLayout form(&dialog);
	form.setContentsMargins(26,22,26,22);
	form.setVerticalSpacing(12);
	QLineEdit login, password, repeat;
	repeat.setEchoMode(QLineEdit::Password);
	repeat.setMaxLength(128);
	login.setMaxLength(31);
	password.setMaxLength(128);
	password.setEchoMode(QLineEdit::Password);
	QLabel message;
	message.setStyleSheet("color:#b42336");
	message.setWordWrap(true);
	QDialogButtonBox buttons(QDialogButtonBox::Ok | QDialogButtonBox::Cancel);
	buttons.button(QDialogButtonBox::Ok)->setText(first ? "Создать" : "Войти");
	buttons.button(QDialogButtonBox::Cancel)->setText("Отмена");
	form.addRow("Имя пользователя", &login);
	form.addRow("Пароль", &password);
	form.addRow("Повтор пароля", &repeat);
	form.setRowVisible(&repeat, first);
	if (first)
		password.setPlaceholderText("От 12 до 128 символов");
	QCheckBox show("Показать пароль");
	form.addRow("",&show);
	QObject::connect(&show,&QCheckBox::toggled,&password,[&](bool visible) {
		password.setEchoMode(visible ? QLineEdit::Normal : QLineEdit::Password);
	});
	form.addRow(&message);
	form.addRow(&buttons);
	QTimer timer;
	QDeadlineTimer deadline;
	QString blockedLogin;
	QPushButton* submit = buttons.button(QDialogButtonBox::Ok);
	auto UpdateTimer = [&]() {
		int seconds = int((deadline.remainingTime() + 999) / 1000);
		bool blocked = seconds > 0 && login.text().trimmed() == blockedLogin;
		submit->setEnabled(!blocked);
		if (blocked)
			message.setText(QString("Повторите вход через %1 с.").arg(seconds));
		else if (login.text().trimmed() == blockedLogin)
			message.clear();
		if (seconds == 0)
			timer.stop();
	};
	QObject::connect(&timer, &QTimer::timeout, &dialog, UpdateTimer);
	QObject::connect(&login, &QLineEdit::textChanged, &dialog, [&]() {
		if (timer.isActive())
		{
			message.clear();
			UpdateTimer();
		}
	});
	QObject::connect(&buttons,&QDialogButtonBox::rejected,&dialog,&QDialog::reject);
	QObject::connect(&buttons,&QDialogButtonBox::accepted,&dialog,[&]() {
		try
		{
			QString name = login.text().trimmed();
			if (db.temporary && password.text() == initial)
				throw InputError("Выберите пароль, отличный от стартового.");
			if ((first || db.temporary) && password.text() != repeat.text())
				throw InputError("Пароли не совпадают.");

			if (first)
			{
				db.CreateUser(name, name + "@example.com", "admin", password.text());
				first = false;
				qunsetenv("INSTALL_TOKEN");
			}
			if (db.temporary)
				db.ChangePassword(password.text());
			else
			{
				int seconds = db.Open(name, password.text());
				if (seconds > 0)
				{
					password.clear();
					show.setChecked(false);
					blockedLogin = name;
					deadline.setRemainingTime(seconds * 1000);
					timer.start(250);
					UpdateTimer();
					return;
				}
				timer.stop();
			}

			if (db.temporary)
			{
				initial = password.text();
				dialog.setWindowTitle("Задайте личный пароль");
				buttons.button(QDialogButtonBox::Ok)->setText("Сохранить");
				login.setReadOnly(true);
				password.clear();
				password.setPlaceholderText("Новый пароль от 12 символов");
				form.setRowVisible(&repeat, true);
				show.setChecked(false);
				message.clear();
				password.setFocus();
				return;
			}
			password.clear();
			dialog.accept();
		}
		catch (const AppError& error)
		{
			message.setText(QString::fromUtf8(error.what()));
			repeat.clear();
			password.clear();
			show.setChecked(false);
			password.setFocus();
		}
	});
	return dialog.exec()==QDialog::Accepted;
}
