#!/usr/bin/env bash
# Home Assistant + Mosquitto + ESPHome backup for ODROID-C5
set -Eeuo pipefail

MOUNT="/mnt/ha-backup"
EXPECTED_UUID="8E5D-E8A5"
BACKUP_DIR="$MOUNT/HomeAssistant/backups"
STAGE_ROOT="/var/tmp"
MAX_FILE_BYTES=4000000000       # safely below FAT32's 4 GiB single-file limit
FREE_MARGIN_BYTES=104857600     # keep 100 MiB free after copying
CONTAINERS=(homeassistant esphome mosquitto)

log() { printf '[%s] %s\n' "$(date '+%F %T')" "$*"; }
die() { log "CHYBA: $*"; exit 1; }

# Prevent two backup jobs from running at the same time.
exec 9>/run/lock/ha-backup.lock
flock -n 9 || die "Záloha už pravdepodobne beží."

[[ $EUID -eq 0 ]] || die "Spusti skript cez sudo."
command -v docker >/dev/null || die "Docker sa nenašiel."
command -v tar >/dev/null || die "tar sa nenašiel."
command -v flock >/dev/null || die "flock sa nenašiel."
command -v sha256sum >/dev/null || die "sha256sum sa nenašiel."

mountpoint -q "$MOUNT" || die "USB nie je pripojené na $MOUNT."
ACTUAL_UUID="$(findmnt -n -o UUID --target "$MOUNT" 2>/dev/null || true)"
[[ "$ACTUAL_UUID" == "$EXPECTED_UUID" ]] || die "Na $MOUNT nie je očakávaný USB disk (UUID $EXPECTED_UUID). Zistené: ${ACTUAL_UUID:-neznáme}."
[[ -w "$MOUNT" ]] || die "USB disk nie je zapisovateľný."

for path in /HA /home/odroid/mosquitto /opt/esphome; do
  [[ -d "$path" ]] || die "Chýba adresár $path."
done

mkdir -p "$BACKUP_DIR"
STAMP="$(date '+%Y-%m-%d_%H-%M-%S')"
FINAL="$BACKUP_DIR/ha_backup_${STAMP}.tar.gz"
PARTIAL="$FINAL.partial"
STAGE="$(mktemp -d "$STAGE_ROOT/ha-backup.XXXXXX")"
ARCHIVE="$STAGE/$(basename "$FINAL")"

declare -A WAS_RUNNING
RESTART_DONE=0

restart_original_containers() {
  local c
  for c in mosquitto esphome homeassistant; do
    if [[ "${WAS_RUNNING[$c]:-false}" == "true" ]]; then
      log "Spúšťam kontajner $c..."
      docker start "$c" >/dev/null || log "VAROVANIE: nepodarilo sa spustiť $c."
    fi
  done
  RESTART_DONE=1
}

cleanup() {
  local status=$?
  if [[ "$RESTART_DONE" -eq 0 ]]; then
    restart_original_containers
  fi
  rm -rf "$STAGE"
  if [[ -f "$PARTIAL" ]]; then rm -f "$PARTIAL"; fi
  exit "$status"
}
trap cleanup EXIT

# Check staging space conservatively before stopping services.
SOURCE_BYTES=0
for path in /HA /home/odroid/mosquitto /opt/esphome; do
  size="$(du -sb "$path" | awk '{print $1}')"
  SOURCE_BYTES=$((SOURCE_BYTES + size))
done
STAGE_FREE="$(df -PB1 "$STAGE_ROOT" | awk 'NR==2 {print $4}')"
(( STAGE_FREE > SOURCE_BYTES + 524288000 )) || die "Na internom disku nie je dostatok voľného miesta na bezpečné vytvorenie archívu."

# Remember which containers were running before the backup.
for c in homeassistant mosquitto esphome; do
  docker inspect "$c" >/dev/null 2>&1 || die "Kontajner $c neexistuje."
  running="$(docker inspect -f '{{.State.Running}}' "$c")"
  WAS_RUNNING[$c]="$running"
done

log "Zastavujem bežiace kontajnery kvôli konzistentnej zálohe..."
# HA first, then ESPHome, then broker.
for c in homeassistant esphome mosquitto; do
  if [[ "${WAS_RUNNING[$c]}" == "true" ]]; then
    docker stop --time 30 "$c" >/dev/null
  fi
done

mkdir -p "$STAGE/root/ha-backup-metadata"
{
  echo "Backup created: $(date --iso-8601=seconds)"
  echo "ODROID hostname: $(hostname)"
  echo
  echo "OS:"
  cat /etc/os-release
  echo
  echo "Kernel:"
  uname -a
  echo
  echo "Docker version:"
  docker version
  echo
  echo "Container configuration (selected fields):"
  for c in homeassistant mosquitto esphome; do
    echo "========== $c =========="
    docker inspect "$c" --format '
Image={{.Config.Image}}
ImageID={{.Image}}
Command={{json .Config.Cmd}}
Entrypoint={{json .Config.Entrypoint}}
Restart={{.HostConfig.RestartPolicy.Name}}
Network={{.HostConfig.NetworkMode}}
Binds={{json .HostConfig.Binds}}
Ports={{json .HostConfig.PortBindings}}
Privileged={{.HostConfig.Privileged}}'
  done
} > "$STAGE/root/ha-backup-metadata/system-and-docker.txt"

cat > "$STAGE/root/ha-backup-metadata/OBNOVA.txt" <<'EOF'
ZALOHA ODROID-C5: Home Assistant, Mosquitto a ESPHome

Obsah archivu:
- HA/                         konfigurácia a databáza Home Assistant
- home/odroid/mosquitto/       konfigurácia, dáta a logy Mosquitto
- opt/esphome/                konfigurácia a súbory ESPHome
- metadata/                   informácie o systéme a Docker kontajneroch

Obnova:
1. Nainštaluj Ubuntu a Docker.
2. Pripoj USB disk a rozbaľ tento archív do koreňového adresára:
   sudo tar --numeric-owner --same-owner -xzpf ha_backup_YYYY-MM-DD_HH-MM-SS.tar.gz -C /
3. Vytvor kontajnery podľa príkazov v samostatnom návode OBNOVA_HA.txt.
4. Spusti najprv Mosquitto, potom ESPHome a nakoniec Home Assistant.
5. Skontroluj logy kontajnerov a funkčnosť zariadení.

Poznámka: Archív obsahuje citlivú konfiguráciu a prípadné heslá. Uchovávaj ho bezpečne.
EOF

log "Vytváram archív (služby sú dočasne zastavené)..."
tar --numeric-owner --xattrs --acls -czpf "$ARCHIVE" \
  -C / HA home/odroid/mosquitto opt/esphome \
  -C "$STAGE" root/ha-backup-metadata

# Start services as soon as the archive has been created; USB copy can happen online.
restart_original_containers

ARCHIVE_BYTES="$(stat -c '%s' "$ARCHIVE")"
(( ARCHIVE_BYTES < MAX_FILE_BYTES )) || die "Archív má viac než bezpečný limit pre FAT32 (4 GB)."
log "Veľkosť novej zálohy: $((ARCHIVE_BYTES / 1048576)) MiB."

# Keep the newest previous backup. Remove older ones only if space is needed.
mapfile -t OLD_BACKUPS < <(find "$BACKUP_DIR" -maxdepth 1 -type f -name 'ha_backup_*.tar.gz' -printf '%f\n' | sort)
while :; do
  FREE_BYTES="$(df -PB1 "$MOUNT" | awk 'NR==2 {print $4}')"
  REQUIRED=$((ARCHIVE_BYTES + FREE_MARGIN_BYTES))
  if (( FREE_BYTES >= REQUIRED )); then
    break
  fi
  if (( ${#OLD_BACKUPS[@]} <= 1 )); then
    die "Na USB nie je dosť miesta. Zachoval som poslednú existujúcu zálohu."
  fi
  OLDEST="${OLD_BACKUPS[0]}"
  log "Uvoľňujem miesto odstránením najstaršej zálohy: $OLDEST"
  rm -f -- "$BACKUP_DIR/$OLDEST"
  OLD_BACKUPS=("${OLD_BACKUPS[@]:1}")
done

log "Kopírujem novú zálohu na USB..."
cp -- "$ARCHIVE" "$PARTIAL"
sync
cmp -s "$ARCHIVE" "$PARTIAL" || die "Kontrola kópie zlyhala."
tar -tzf "$PARTIAL" >/dev/null || die "Kontrola archívu zlyhala."
mv -- "$PARTIAL" "$FINAL"
sync

log "Záloha úspešne dokončená: $FINAL"
log "Kontrola SHA-256:"
sha256sum "$FINAL"
log "Voľné miesto na USB:"
df -h "$MOUNT"
