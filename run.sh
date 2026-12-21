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
 -f /docker-entrypoint-initdb.d/6_risk_keywords.sql
docker compose exec -T db psql -X -U postgres -d corp -v ON_ERROR_STOP=1 -f /docker-entrypoint-initdb.d/7_mail.sql
docker compose exec -T db psql -X -U postgres -d corp -v ON_ERROR_STOP=1 -f /docker-entrypoint-initdb.d/8_report_import.sql
for script in 9_security 9a_letters 9b_reports 9c_backup; do
 docker compose exec -T db psql -X -U postgres -d corp -v ON_ERROR_STOP=1 -f "/docker-entrypoint-initdb.d/$script.sql"
done
docker compose build app
if [ "${1:-}" = init ]; then
 INSTALL_TOKEN=$(openssl rand -hex 32)
 export INSTALL_TOKEN
 { printf '%s\n' "$INSTALL_TOKEN"; cat setup_admin.sql; } |
  docker compose exec -T db sh -c 'IFS= read -r INSTALL_TOKEN && export INSTALL_TOKEN && exec psql -X -U postgres -d corp -v ON_ERROR_STOP=1'
 docker compose run --rm --no-deps -e INSTALL_TOKEN app
else
 docker compose run --rm --no-deps app
fi
