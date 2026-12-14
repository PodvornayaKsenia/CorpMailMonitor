#include "Validation.h"
#include "Database.h"
#include <QRegularExpression>
#include <charconv>
#include <limits>
#include <string>

using namespace std;

uint64_t ParseId(const QString& text)
{
	string digits = text.toStdString();
	uint64_t id = 0;
	const char* end = digits.data() + digits.size();
	from_chars_result result = from_chars(digits.data(),end,id);
	if (result.ec != errc() || result.ptr != end || id == 0 ||
		id > static_cast<uint64_t>(numeric_limits<int64_t>::max()))
		throw InputError("Введите целый ID от 1 до 9223372036854775807 без пробелов и знаков.");
	return id;
}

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
