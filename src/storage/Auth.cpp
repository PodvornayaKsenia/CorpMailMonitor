#include "Database.h"
#include <QRegularExpression>
#include <openssl/evp.h>
#include <openssl/hmac.h>
#include <openssl/rand.h>

static void CheckLogin(const QString& name)
{
	QRegularExpression pattern("^[a-z][a-z0-9_]{2,30}$");
	if (!pattern.match(name).hasMatch())
		throw InputError("Логин от 3 до 31 знака. Начните со строчной латинской буквы. Допустимы цифры и _.");
}

static QByteArray PasswordKey(const QString& password, const QByteArray& salt)
{
	QByteArray bytes = password.toUtf8();
	unsigned char key[32];
	int result = PKCS5_PBKDF2_HMAC(
		bytes.constData(), bytes.size(),
		reinterpret_cast<const unsigned char*>(salt.constData()), salt.size(),
		600000, EVP_sha256(), sizeof(key), key
	);
	OPENSSL_cleanse(bytes.data(), bytes.size());
	if (result != 1)
		throw InputError("Не удалось обработать пароль.");

	QByteArray value(reinterpret_cast<const char*>(key), sizeof(key));
	OPENSSL_cleanse(key, sizeof(key));
	return value;
}

static QVariantMap NewPassword(const QString& password)
{
	if (password.trimmed().size() < 12 || password.size() > 128)
		throw InputError("Пароль должен содержать от 12 до 128 символов.");

	QByteArray salt(16, 0);
	if (RAND_bytes(reinterpret_cast<unsigned char*>(salt.data()), salt.size()) != 1)
		throw InputError("Не удалось создать соль.");

	QByteArray key = PasswordKey(password, salt);
	QVariantMap values;
	values.insert("salt", QString::fromLatin1(salt.toHex()));
	values.insert("secret", QString::fromLatin1(key.toHex()));
	OPENSSL_cleanse(key.data(), key.size());
	return values;
}

bool Database::FirstRun()
{
	connection.close();
	login.clear();
	admin = false;
	security = false;
	temporary = false;
	if (!connection.open("mail_client", qEnvironmentVariable("CLIENT_PASSWORD")))
		throw DatabaseError("Не удалось подключиться к базе.");

	QSqlQuery result = Run("firstRun");
	if (!result.next())
		throw DatabaseError("Не удалось проверить установку.");
	return result.value(0).toBool();
}

void Database::CreateUser(const QString& name, const QString& email,
	const QString& job, const QString& password)
{
	CheckLogin(name);
	QVariantMap values = NewPassword(password);
	values.insert("login", name);
	values.insert("email", email);
	values.insert("job", job);
	values.insert("token", qEnvironmentVariable("INSTALL_TOKEN", ""));
	Run("createUser", values);
}

void Database::Open(const QString& name, const QString& password)
{
	CheckLogin(name);
	QSqlQuery request = Run("challenge", {{"login", name}});
	if (!request.next())
		throw DatabaseError("Не удалось начать вход.");

	// Первые 16 байт содержат соль, остальные 32 меняются при каждом входе.
	QByteArray data = QByteArray::fromHex(request.value(0).toByteArray());
	if (data.size() != 48)
		throw DatabaseError("Ошибка данных входа.");

	QByteArray key = PasswordKey(password, data.left(16));
	unsigned char answer[32];
	bool ready = HMAC(EVP_sha256(), key.constData(), key.size(),
		reinterpret_cast<const unsigned char*>(data.constData() + 16),
		32, answer, nullptr) != nullptr;
	OPENSSL_cleanse(key.data(), key.size());
	if (!ready)
		throw DatabaseError("Не удалось проверить пароль.");

	QByteArray proof(reinterpret_cast<const char*>(answer), sizeof(answer));
	QSqlQuery session = Run("session", {{"answer", QString::fromLatin1(proof.toHex())}});
	if (!session.next())
		throw InputError("Неверный логин или пароль. Возможно, вход отключён.");

	int seconds = session.value(3).toInt();
	if (seconds > 0)
		throw InputError(QString("Слишком много попыток. Повторите вход через %1 с.").arg(seconds));
	login = session.value(0).toString();
	QString job = session.value(1).toString();
	admin = job == "admin";
	security = admin || job == "security";
	temporary = session.value(2).toBool();
}

void Database::ChangePassword(const QString& password)
{
	Run("changePassword", NewPassword(password));
	temporary = false;
}
