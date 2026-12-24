#!/bin/sh
set -eu
cd "$(dirname "$0")"
sh setup.sh
: "${DISPLAY:?Запусти из графического сеанса Ubuntu с X11 или XWayland}"
umask 077
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
xauth nlist "$DISPLAY" > "$tmp"
if [ ! -s "$tmp" ]; then
 echo "Для DISPLAY нет записи xauth. Проверь DISPLAY и XAUTHORITY в графическом терминале." >&2
 exit 1
fi
ticket=$(mktemp ./display.xauth.XXXXXX)
trap 'rm -f "$tmp" "$ticket"' EXIT
sed 's/^..../ffff/' "$tmp" | xauth -f "$ticket" nmerge -
mv "$ticket" display.xauth
mkdir -p backups
chmod 700 backups
docker compose up -d --wait db preview
docker compose exec -T db psql -X -U postgres -d corp -v ON_ERROR_STOP=1 \
 -f /docker-entrypoint-initdb.d/06_risk_keywords.sql
docker compose exec -T db psql -X -U postgres -d corp -v ON_ERROR_STOP=1 -f /docker-entrypoint-initdb.d/07_mail_processing.sql
docker compose exec -T db psql -X -U postgres -d corp -v ON_ERROR_STOP=1 -f /docker-entrypoint-initdb.d/08_summary_import.sql
for script in 09_login_security 10_mail_review 11_reports 12_backup_settings; do
 docker compose exec -T db psql -X -U postgres -d corp -v ON_ERROR_STOP=1 -f "/docker-entrypoint-initdb.d/$script.sql"
done
docker compose build app
first=$(docker compose exec -T db psql -X -U postgres -d corp -v ON_ERROR_STOP=1 -At -f - < sql/firstRun.sql)
if [ "$first" = t ]; then
 INSTALL_TOKEN=$(openssl rand -hex 32)
 export INSTALL_TOKEN
 { printf '%s\n' "$INSTALL_TOKEN"; cat setup_admin.sql; } |
  docker compose exec -T db sh -c 'IFS= read -r INSTALL_TOKEN && export INSTALL_TOKEN && exec psql -X -U postgres -d corp -v ON_ERROR_STOP=1'
 docker compose run --rm --no-deps -e INSTALL_TOKEN app
else
 docker compose run --rm --no-deps app
fi
