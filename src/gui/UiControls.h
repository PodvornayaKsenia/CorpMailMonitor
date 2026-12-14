#pragma once
#include <QPushButton>
#include <QBoxLayout>
#include <functional>
inline QPushButton* Button(QBoxLayout* layout, const QString& text, const std::function<void()>& action)
{
	QPushButton* button = new QPushButton(text);
	button->setAutoDefault(false);
	layout->addWidget(button);
	QObject::connect(button,&QPushButton::clicked,button,action);
	return button;
}

