#include "Validation.h"
#include "Database.h"
#include <QRegularExpression>

void CheckFields(const QString& recipient, const QString& subject)
{
	static const QRegularExpression address(
		R"(^[A-Za-z0-9_%+-]+(?:\.[A-Za-z0-9_%+-]+)*@[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?(?:\.[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?)+\z)");
	if (recipient.size()>254 || recipient.section('@',0,0).size()>64 || !address.match(recipient).hasMatch())
		throw InputError("Введите адрес вида name@example.org. Проверьте точки и домен.");
	if (subject.trimmed().isEmpty() || subject.size()>200 ||
		subject.contains(QRegularExpression("[[:cntrl:]]")))
		throw InputError("Тема должна содержать от 1 до 200 символов без управляющих знаков.");
}
