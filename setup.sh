#!/bin/sh
set -eu
cd "$(dirname "$0")"
umask 077

for key in DB_PASSWORD CLIENT_PASSWORD PREVIEW_PASSWORD READER_PASSWORD; do
	if ! grep -qs "^${key}=" .env; then
		value=$(openssl rand -hex 24)
		printf '\n%s=%s\n' "$key" "$value" >> .env
	fi
done

if ! grep -q '^APP_UID=' .env; then
	printf 'APP_UID=%s\nAPP_GID=%s\n' "$(id -u)" "$(id -g)" >> .env
fi
