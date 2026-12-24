#!/bin/sh
set -eu

version=1.0.0
project=$(pwd)
output="${1:-$project/../CorpMailMonitor-release}"
mkdir -p "$output"
output=$(cd "$output" && pwd)
stage=$(mktemp -d)
container=
cleanup()
{
	if [ -n "$container" ]; then
		docker rm "$container" >/dev/null 2>&1 || true
	fi
	rm -rf "$stage"
}
trap cleanup EXIT

target="$stage/usr/share/corpmail-monitor"
mkdir -p "$target" "$stage/DEBIAN" "$stage/usr/bin" "$stage/usr/share/applications"

for file in Makefile README.md compose.yaml demo_mail.json run.sh setup.sh setup_admin.sql .dockerignore; do
	install -m 644 "$file" "$target/$file"
done

find init preview sql -type f -name '*.sql' | while IFS= read -r file; do
	install -D -m 644 "$file" "$target/$file"
done

docker build --platform linux/amd64 --target build -t corpmail-release-builder:local .
container=$(docker create corpmail-release-builder:local)
docker cp "$container:/work/build/CorpMailMonitor" "$target/CorpMailMonitor"
chmod 755 "$target/CorpMailMonitor"
docker rm "$container" >/dev/null
container=

cat > "$target/Dockerfile" <<'RUNTIME'
FROM debian:trixie-slim
RUN apt-get update && apt-get install -y --no-install-recommends libssl3t64 libqt6widgets6 libqt6sql6-psql qt6-qpa-plugins qt6-translations-l10n fonts-dejavu-core libxcb-cursor0 && rm -rf /var/lib/apt/lists/*
COPY CorpMailMonitor demo_mail.json /opt/corpmail/
COPY sql /opt/corpmail/sql
ENV PATH="/opt/corpmail:${PATH}"
USER 1000:1000
CMD ["CorpMailMonitor"]
RUNTIME

cat > "$stage/DEBIAN/control" <<CONTROL
Package: corpmail-monitor
Version: $version
Section: utils
Priority: optional
Architecture: amd64
Maintainer: CorpMail Monitor
Depends: make, openssl, xauth, util-linux, zenity
Description: Corporate email monitoring
 Desktop application for recording and reviewing corporate mail.
 Requires Docker Engine and Docker Compose v2.
CONTROL

cat > "$stage/usr/bin/corpmail" <<'LAUNCHER'
#!/bin/sh
set -eu

if [ "$(id -u)" -eq 0 ]; then
	echo "Запускайте программу от обычного пользователя."
	exit 1
fi

if ! docker compose version >/dev/null 2>&1 || ! docker info >/dev/null 2>&1; then
	echo "Требуются Docker Engine, Docker Compose v2 и доступ пользователя к Docker."
	exit 1
fi

case "${1:-run}" in
	init|run|stop) action="${1:-run}" ;;
	*) echo "Используйте corpmail init, corpmail или corpmail stop."; exit 1 ;;
esac

umask 077
source=/usr/share/corpmail-monitor
folder="${XDG_DATA_HOME:-$HOME/.local/share}/corpmail-monitor"
mkdir -p "$folder"
chmod 700 "$folder"
exec 9>"$folder/.lock"
if ! flock -n 9; then
	echo "Программа уже запущена. Закройте её перед повторным запуском."
	exit 1
fi

cp -R "$source/." "$folder/"
chmod -R a+rX "$folder/sql" "$folder/init" "$folder/preview"
chmod 755 "$folder/CorpMailMonitor"
chmod 644 "$folder/demo_mail.json"
cd "$folder"
export COMPOSE_PROJECT_NAME="corpmail-installed-$(id -u)"
export APP_IMAGE_TAG=installed
if [ "$action" = stop ] && [ ! -f .env ]; then
	exit 0
fi
make "$action"
LAUNCHER

chmod 755 "$stage/usr/bin/corpmail"

sed -i '/^[[:space:]]*docker compose run /i\ if [ -n "${CORPMAIL_READY:-}" ]; then touch "$CORPMAIL_READY"; fi' "$target/run.sh"
sed -i 's/docker compose run --rm/docker compose run -T --rm/g' "$target/run.sh"

cat > "$stage/usr/bin/corpmail-desktop" <<'DESKTOP_RUN'
#!/bin/sh

umask 077
folder="${XDG_DATA_HOME:-$HOME/.local/share}/corpmail-monitor"
mkdir -p "$folder"
chmod 700 "$folder"

log="$folder/startup.log"
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT

export CORPMAIL_READY="$temp/ready"

corpmail >"$log" 2>&1 </dev/null &
pid=$!

(
    echo "# Подготовка базы данных PostgreSQL..."
    while kill -0 "$pid" 2>/dev/null && [ ! -f "$CORPMAIL_READY" ]; do
        sleep 0.3
    done
    echo 100
) | zenity --progress --pulsate --auto-close --no-cancel \
    --title="CorpMail Monitor" \
    --text="Подготовка приложения..." \
    --width=380

if ! wait "$pid"; then
    zenity --error --title="CorpMail Monitor" \
        --text="Не удалось запустить программу. Журнал: $log"
fi
DESKTOP_RUN

chmod 755 "$stage/usr/bin/corpmail-desktop"

cat > "$stage/usr/share/applications/corpmail-monitor.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=CorpMail Monitor
Comment=Учёт и контроль корпоративной почты
Exec=/usr/bin/corpmail-desktop
Icon=mail-message-new
Terminal=false
Categories=Office;Network;
DESKTOP

package="corpmail-monitor_${version}_amd64.deb"
dpkg-deb --root-owner-group --build "$stage" "$output/$package"
(
	cd "$output"
	sha256sum "$package" > SHA256SUMS
	sha256sum -c SHA256SUMS
)
echo "$output"
