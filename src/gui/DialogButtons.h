#pragma once
#include <QDialog>
#include <QDialogButtonBox>
#include <QFormLayout>
#include <QPushButton>
inline void DialogButtons(QFormLayout& form, QDialog& dialog, const QString& action = "Сохранить")
{
	QDialogButtonBox* buttons = new QDialogButtonBox(QDialogButtonBox::Ok | QDialogButtonBox::Cancel);
	buttons->button(QDialogButtonBox::Ok)->setText(action);
	buttons->button(QDialogButtonBox::Cancel)->setText("Отмена");
	form.addRow(buttons);
	QObject::connect(buttons,&QDialogButtonBox::accepted,&dialog,&QDialog::accept);
	QObject::connect(buttons,&QDialogButtonBox::rejected,&dialog,&QDialog::reject);
}


#include <QMessageBox>
#include <QLabel>

inline QLabel* ErrorLabel(QFormLayout& form)
{
	QLabel* error = new QLabel;
	error->setStyleSheet("color:#b42336");
	error->setWordWrap(true);
	error->setTextFormat(Qt::PlainText);
	form.addRow(error);
	return error;
}

inline bool Confirm(QWidget* parent, const QString& question, const QString& action)
{
	QMessageBox box(QMessageBox::Warning,"Подтверждение","",QMessageBox::NoButton,parent);
	box.setTextFormat(Qt::PlainText);
	box.setText(question);
	QPushButton* yes = box.addButton(action,QMessageBox::AcceptRole);
	box.setDefaultButton(box.addButton("Отмена",QMessageBox::RejectRole));
	box.exec();
	return box.clickedButton()==yes;
}
