#include "MailAnalyzer.h"
#include "Database.h"
#include "Validation.h"
#include <QDateTime>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QRegularExpression>
#include <QSet>
#include <QUrl>

MailAnalyzer::MailAnalyzer(Database& database)
{
	QSqlQuery query = database.Run("mailSettings");
	if (!query.next())
		throw DatabaseError("Нет доступа к правилам проверки.");
	revision = query.value(0).toInt();
	settings = QJsonDocument::fromJson(query.value(1).toByteArray()).object();
}

void MailAnalyzer::Save(Database& database)
{
	QString data = QString::fromUtf8(QJsonDocument(settings).toJson(QJsonDocument::Compact));
	database.Run("saveSettings", {{"revision", revision}, {"settings", data}});
}

static QString Normalize(QString text)
{
	// Заменяем только целые словоформы из словаря.
	static const QMap<QString, QString> forms = {
		{"пароль", "парол(ь|я|ю|ем|е|и|ей|ям|ями|ях)"},
		{"список", "спис(ок|ка|ку|ком|ке|ки|ков|кам|ками|ках)"},
		{"база", "баз(а|ы|е|у|ой|ам|ами|ах)?"},
		{"данные", "данн(ые|ых|ым|ыми)"},
		{"ключ", "ключ(а|у|ом|е|и|ей|ам|ами|ах)?"},
		{"код", "код(а|у|ом|е|ы|ов|ам|ами|ах)?"},
		{"введите", "введи(те)?|ввести"},
		{"подтвердите", "подтверди(те)?|подтвердить"},
		{"пришлите", "пришли(те)?|прислать"},
		{"отправьте", "отправь(те)?|отправить"},
		{"оплатите", "оплати(те)?|оплатить"},
		{"переведите", "переведи(те)?|перевести"}
	};
	static const QRegularExpression separator("[^а-яa-z0-9_]+");
	text = text.toLower().replace("ё", "е").replace(separator, " ").simplified();
	text = " " + text + " ";
	for (QMap<QString, QString>::const_iterator it = forms.begin(); it != forms.end(); ++it)
		text.replace(QRegularExpression(" (?:" + it.value() + ")(?= )"), " " + it.key());

	text.replace(QRegularExpression(" (логин|токен|клиент|сотрудник|паспорт|скан|счет|реквизит)(а|у|ом|е|ы|и|ов|ам|ами|ах)?(?= )"), " \\1");
	text.replace(QRegularExpression(" (нов|закрыт|паспортн|конфиденциальн|коммерческ|служебн|внутренн)(ый|ий|ое|ее|ая|ые|ие|ых|их|ым|им|ыми|ими|ого|его|ую|ой|ому|ему|ом|ем)(?= )"), " \\1");
	text.replace(QRegularExpression(" (ссылк|тайн)(а|е|и|у|ой)(?= )"), " \\1");
	text.replace(QRegularExpression(" (доступ|пользовани)(а|у|ом|е|я|ю|ем|и)?(?= )"), " \\1");
	return text;
}

static bool ValidCard(const QString& number)
{
	int sum = 0;
	bool twice = false;
	for (int i = number.size() - 1; i >= 0; --i)
	{
		int digit = number[i].digitValue();
		if (twice)
			digit *= 2;
		if (digit > 9)
			digit -= 9;
		sum += digit;
		twice = !twice;
	}
	return sum > 0 && sum % 10 == 0;
}

static void FindCards(QString& text, QSet<QString>& cards)
{
	static const QRegularExpression pattern("(?<![0-9])(?:[0-9][ -]?){13,18}[0-9](?![0-9])");
	QRegularExpressionMatchIterator matches = pattern.globalMatch(text);
	QString masked;
	int start = 0;
	while (matches.hasNext())
	{
		QRegularExpressionMatch match = matches.next();
		QString number = match.captured().remove(' ').remove('-');
		if (ValidCard(number))
			cards.insert(number);
		masked += text.mid(start, match.capturedStart() - start) + "[номер скрыт]";
		start = match.capturedEnd();
	}
	text = masked + text.mid(start);
}

QJsonObject MailAnalyzer::Check(QJsonObject letter, const QString& email) const
{
	QString sender = letter["sender"].toString().toLower();
	QString recipient = letter["recipient"].toString().toLower();
	QString subject = letter["subject"].toString();
	QString body = letter["body"].toString();
	CheckFields(sender, subject);
	CheckFields(recipient, subject);
	bool incoming = recipient == email && !sender.endsWith("@example.com");
	bool outgoing = sender == email;
	if (!incoming && !outgoing)
		throw InputError("Проверьте адрес сотрудника и направление письма.");
	if (letter["id"].toString().trimmed().isEmpty() || letter["id"].toString().size() > 80 ||
		!letter["body"].isString() || !letter["attachments"].isArray() ||
		!QDateTime::fromString(letter["sent"].toString(), Qt::ISODate).isValid() ||
		!letter["sent"].toString().endsWith('Z'))
		throw InputError("Проверьте поля id, body, attachments и дату в UTC.");

	QMap<QString, QString> parts;
	parts["Тема"] = subject;
	parts["Текст"] = body;
	QStringList names;
	bool executable = false;
	for (const QJsonValue& value : letter["attachments"].toArray())
	{
		QJsonObject file = value.toObject();
		QString name = file["name"].toString().trimmed();
		if (name.isEmpty() || !file["text"].isString())
			throw InputError("Каждому вложению нужны имя и текст.");
		names << name;
		if (name.endsWith(".exe", Qt::CaseInsensitive))
			executable = true;
		parts["Вложение " + QString::number(names.size())] = file["text"].toString();
	}

	QStringList phrases;
	QStringList links;
	QStringList unknown;
	QStringList known;
	QSet<QString> cards;
	QJsonArray dictionary = settings[incoming ? "incoming" : "outgoing"].toArray();
	QJsonArray trusted = settings["trusted"].toArray();
	static const QRegularExpression url(R"(https?://[^\s<>"']+)", QRegularExpression::CaseInsensitiveOption);
	for (QMap<QString, QString>::iterator it = parts.begin(); it != parts.end(); ++it)
	{
		QString text = Normalize(it.value());
		for (const QJsonValue& entry : dictionary)
		{
			if (text.contains(Normalize(entry.toString())))
				phrases << it.key() + " — «" + entry.toString() + "»";
		}
		FindCards(it.value(), cards);
		if (!incoming)
			continue;

		QRegularExpressionMatchIterator matches = url.globalMatch(it.value());
		while (matches.hasNext())
		{
			QString link = matches.next().captured().remove(QRegularExpression("[.,;!?)]+$"));
			QUrl address(link, QUrl::StrictMode);
			if (!address.isValid() || address.host().isEmpty() || !address.userInfo().isEmpty())
				continue;
			links << address.toString();
			if (!trusted.contains(address.host().toLower()))
				unknown << address.host();
			else
				known << address.host();
		}
	}

	int risk = 0;
	QStringList reasons;
	if (!phrases.isEmpty())
	{
		risk += 20;
		reasons << "Стоп-фразы (+20). " + phrases.join(", ");
	}
	if (!unknown.isEmpty())
	{
		risk += 30;
		unknown.removeDuplicates();
		reasons << "Вне доверенного списка (+30) — " + unknown.join(", ");
	}
	if (incoming && settings["blocked"].toArray().contains(sender))
	{
		risk += 40;
		reasons << "Нежелательный отправитель (+40)";
	}
	if (incoming && executable)
	{
		risk += 80;
		reasons << "Расширение .exe (+80)";
	}
	if (outgoing && !cards.isEmpty())
	{
		int points = cards.size() >= 10 ? 90 : 60;
		risk += points;
		reasons << QString("Возможные номера карт — %1 (+%2)").arg(cards.size()).arg(points);
	}

	links.removeDuplicates();
	return {
		{"id", letter["id"].toString()}, {"sent", letter["sent"].toString()},
		{"sender", sender}, {"recipient", recipient}, {"subject", parts["Тема"]},
		{"body", parts["Текст"]}, {"files", QJsonArray::fromStringList(names)},
		{"direction", incoming ? "in" : "out"}, {"risk", risk},
		{"reasons", reasons.join("\n")}, {"links", QJsonArray::fromStringList(links)},
		{"trusted", QJsonArray::fromStringList(known)},
		{"revision", revision}
	};
}

int MailAnalyzer::Import(Database& database, const QString& file, const QString& login, const QString& email)
{
	QFile source(file);
	if (!source.open(QIODevice::ReadOnly) || !QFileInfo(file).isFile() || QFileInfo(file).isSymLink() || source.size() > 1024 * 1024)
		throw InputError("Выберите доступный JSON размером до 1 МБ.");
	QByteArray bytes = source.read(1024 * 1024 + 1);
	if (bytes.size() > 1024 * 1024 || source.error() != QFileDevice::NoError)
		throw InputError("Не удалось прочитать файл до 1 МБ.");
	QJsonDocument data = QJsonDocument::fromJson(bytes);
	QJsonArray letters = data.array();
	if (letters.isEmpty() || letters.size() > 100)
		throw InputError("В JSON нужен массив от 1 до 100 писем.");

	QJsonArray checked;
	QSet<QString> ids;
	for (const QJsonValue& value : letters)
	{
		QJsonObject letter = value.toObject();
		QString id = letter["id"].toString();
		if (ids.contains(id))
			throw InputError("В файле повторяется идентификатор письма.");
		ids.insert(id);
		for (const QString& field : {QString("sender"), QString("recipient")})
		{
			if (letter[field].toString() == "{employee}")
				letter[field] = email;
		}
		checked.append(Check(letter, email));
	}

	QString json = QString::fromUtf8(QJsonDocument(checked).toJson(QJsonDocument::Compact));
	QSqlQuery result = database.Run("importMail", {
		{"person", login}, {"revision", revision}, {"letters", json}
	});
	if (!result.next())
		throw DatabaseError("Не удалось получить результат импорта.");
	return result.value(0).toInt();
}
