#include "BackupCrypto.h"
#include "Errors.h"
#include <openssl/crypto.h>
#include <openssl/evp.h>
#include <openssl/rand.h>

namespace
{
	const QByteArray magic = "CMB1";
	constexpr int saltSize = 16;
	constexpr int nonceSize = 12;
	constexpr int tagSize = 16;
	constexpr int keySize = 32;
	constexpr int iterations = 600000;
	constexpr int prefixSize = 4 + saltSize + nonceSize;

	QByteArray Transform(const QByteArray& input, const QString& password,
		const QByteArray& prefix, QByteArray& tag, bool encrypt)
	{
		BackupCrypto::CheckPassword(password);
		const unsigned char* salt = reinterpret_cast<const unsigned char*>(prefix.constData()+4);
		const unsigned char* nonce = salt+saltSize;

		QByteArray pass = password.toUtf8();
		unsigned char key[keySize] = {};
		bool derived = PKCS5_PBKDF2_HMAC(pass.constData(), pass.size(), salt, saltSize,
			iterations, EVP_sha256(), keySize, key) == 1;
		OPENSSL_cleanse(pass.data(), pass.size());

		if (!derived)
		{
			OPENSSL_cleanse(key, sizeof(key));
			throw InputError("Не удалось получить ключ для резервной копии.");
		}

		EVP_CIPHER_CTX* context = EVP_CIPHER_CTX_new();
		bool ok = context
			&& EVP_CipherInit_ex(context, EVP_aes_256_gcm(), nullptr, key, nonce, encrypt) == 1;
		OPENSSL_cleanse(key, sizeof(key));

		int headerBytes = 0;
		int written = 0;
		int extra = 0;
		QByteArray output(input.size()+EVP_MAX_BLOCK_LENGTH, Qt::Uninitialized);
		unsigned char* bytes = reinterpret_cast<unsigned char*>(output.data());

		if (ok)
			ok = EVP_CipherUpdate(context, nullptr, &headerBytes,
				reinterpret_cast<const unsigned char*>(prefix.constData()), prefix.size()) == 1;
		if (ok && !encrypt)
			ok = EVP_CIPHER_CTX_ctrl(context, EVP_CTRL_GCM_SET_TAG, tagSize, tag.data()) == 1;
		if (ok)
			ok = EVP_CipherUpdate(context, bytes, &written,
				reinterpret_cast<const unsigned char*>(input.constData()), input.size()) == 1;
		if (ok)
			ok = EVP_CipherFinal_ex(context, bytes+written, &extra) == 1;
		if (ok && encrypt)
			ok = EVP_CIPHER_CTX_ctrl(context, EVP_CTRL_GCM_GET_TAG, tagSize, tag.data()) == 1;
		EVP_CIPHER_CTX_free(context);

		if (!ok)
		{
			OPENSSL_cleanse(output.data(), output.size());
			throw InputError(encrypt ? "Не удалось зашифровать копию." :
				"Неверный пароль копии или файл повреждён.");
		}

		output.resize(written+extra);
		return output;
	}
}

bool BackupCrypto::IsEncrypted(const QByteArray& data)
{
	return data.startsWith(magic);
}

void BackupCrypto::CheckPassword(const QString& password)
{
	if (password.size() < 12 || password.size() > 128 || password.trimmed().isEmpty())
		throw InputError("Пароль файла должен содержать от 12 до 128 символов.");
}

QByteArray BackupCrypto::Encrypt(const QByteArray& data, const QString& password)
{
	QByteArray random(saltSize+nonceSize, Qt::Uninitialized);
	if (RAND_bytes(reinterpret_cast<unsigned char*>(random.data()), random.size()) != 1)
		throw InputError("Не удалось подготовить шифрование копии.");

	QByteArray prefix = magic+random;
	QByteArray tag(tagSize, 0);
	QByteArray encrypted = Transform(data, password, prefix, tag, true);
	return prefix+tag+encrypted;
}

QByteArray BackupCrypto::Decrypt(const QByteArray& data, const QString& password)
{
	if (!IsEncrypted(data) || data.size() <= headerSize)
		throw InputError("Неверный формат зашифрованной копии.");

	QByteArray tag = data.mid(prefixSize, tagSize);
	return Transform(data.mid(headerSize), password, data.left(prefixSize), tag, false);
}
