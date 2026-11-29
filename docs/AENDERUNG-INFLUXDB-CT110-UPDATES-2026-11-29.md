# Änderung: System- und InfluxDB-Updates für CT 110 (`influxdb`) auf `proxmox3`

## Ergebnis und Umfang

Am 29. November 2026 wurde der LXC-Container CT 110 (`influxdb`, `192.168.40.218`, Host `proxmox3`) vollständig aktualisiert und anschließend neu gestartet. Die ursprüngliche Prüfung hatte **129 ausstehende Paketaktualisierungen** (Debian `13.4` auf `13.8`, `influxdb2` `2.8.0-1` auf `2.10.1-1`, `influxdb2-cli` `2.7.5-3` auf `2.9.1-1`) sowie eine deaktivierte APT-Signaturprüfung (`[trusted=yes]`) für das InfluxData-Repository ergeben.

Geänderter Umfang:

| Komponente | Vorher | Nachher | Ort / Beleg |
| --- | --- | --- | --- |
| Debian-Basis (`trixie`) | `13.4` (`base-files 13.8+deb13u4`) | `13.8` (`base-files 13.8+deb13u8`) | `/etc/os-release` in CT 110 |
| `influxdb2` | `2.8.0-1` (Build Dez. 2025) | `2.10.1-1` (`InfluxDB v2.10.1`) | `influxd version` in CT 110 |
| `influxdb2-cli` | `2.7.5-3` | `2.9.1-1` | `dpkg -l`, `influx version` in CT 110 |
| `telegraf` & Keyring | `1.40.4-1` & `2026.01.09` | `1.40.4-1` & `2026.01.09` (bereits aktuell) | `dpkg -l` in CT 110 |
| InfluxData-APT-Quelle | `deb [trusted=yes] https://repos.influxdata.com/debian trixie stable` | `deb [signed-by=/usr/share/keyrings/influxdata-archive.gpg] https://repos.influxdata.com/debian trixie stable` | `/etc/apt/sources.list.d/influxdb.list` |
| Betriebszustand | Laufend ohne aktuelle Sicherheitspatches | `129` Pakete aktualisiert, Neustart über `pct reboot 110` | `pct status 110`, `apt list --upgradable` |

Während des `apt-get upgrade` und des anschließenden Container-Neustarts waren `influxdb.service` (Port `8086`) und `telegraf.service` kurzzeitig nicht erreichbar. Alle Konfigurationsdateien blieben erhalten (`--force-confdef` / `--force-confold`).

## Istzustand und Abhängigkeiten

- **Host und Container:** `proxmox3` (`192.168.10.13`, Proxmox VE) → Bridge `vmbr0` → LXC CT 110 (`influxdb`, `192.168.40.218`, Segment `iot`, unprivilegiert, `nesting=1`, `4` Kerne, `cpulimit: 2`, `1024 MiB` RAM, `512 MiB` Swap, Root-Disk `local-lvm:vm-110-disk-0` mit `7,8 GiB`, `onboot: 0`).
- **Verwaltungsweg:** WSL-SSH auf `jaylab-proxmox3` (`pct exec 110`, `pct reboot 110`, `vzdump 110`).
- **Aktive Dienste:** `influxdb.service` (`*:8086`, 4 Storage-Shards), `telegraf.service` (SNMPv3 gegen Synology DS116 → lokales Bucket `synstation`), `ssh.service`, `postfix.service`, `rsyslog.service`.
- **Ausgangsbefund vor dem Update:**
  - `129 upgraded, 0 newly installed, 0 to remove, 0 not upgraded`; keine Pakete auf `hold`.
  - Zahlreiche ausstehende Debian-Sicherheitsupdates (`stable-security`), u. a. `openssl` / `libssl3t64` (`3.5.5` → `3.5.9`), `openssh-server` / `openssh-client`, `libc6`, `systemd` (`257.9` → `257.13`), `curl`, `postfix`, `sudo`, `libkrb5-*`, `bind9-*`, `python3.13`, `python3-jwt`, `python3-urllib3`, `libexpat1`, `util-linux`, `xz-utils`, `zlib1g`, `zstd`.
  - `unattended-upgrades` war nicht aktiv installiert (Paketstatus `rc`).
  - `/etc/apt/sources.list.d/influxdb.list` nutzte `[trusted=yes]`, obwohl `influxdata-archive-keyring 2026.01.09` bereits installiert war und `/usr/share/keyrings/influxdata-archive.gpg` bereitstellte.
  - Das vorangegangene PBS-Backup (`2026-11-29T11:39:43Z`) lag zeitlich **vor** der Installation von `telegraf` und `snmp` (`11:40:36 UTC`).

## Konkrete Änderung

Alle Schritte wurden am 29. November 2026 über `jaylab-proxmox3` ausgeführt:

1. **Frisches PBS-Snapshot-Backup erstellen:**
   ```bash
   vzdump 110 --storage proxmox-backupserver --mode snapshot
   ```
   Ergebnis: `INFO: Backup job finished successfully` (`ct/110/2026-11-29T12:33:26Z`).

2. **InfluxData-APT-Quelle auf Signaturprüfung umstellen:**
   ```bash
   cp -a /etc/apt/sources.list.d/influxdb.list /root/influxdb.list.bak-20261129
   sed -i 's|deb \[trusted=yes\] https://repos.influxdata.com/debian trixie stable|deb [signed-by=/usr/share/keyrings/influxdata-archive.gpg] https://repos.influxdata.com/debian trixie stable|' /etc/apt/sources.list.d/influxdb.list
   apt-get update
   ```
   Ergebnis: `apt-get update` las `security.debian.org`, `ftp.debian.org` und `repos.influxdata.com` ohne Signaturfehler.

3. **System- und InfluxDB-Pakete aktualisieren:**
   ```bash
   DEBIAN_FRONTEND=noninteractive apt-get -y -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold" upgrade
   ```
   Ergebnis: Exit-Code `0`; `129 upgraded, 0 newly installed, 0 to remove and 0 not upgraded`. Bestehende Konfigurationsdateien (z. B. `/etc/influxdb/config.toml`) blieben unverändert.

4. **Gezielter Neustart von CT 110:**
   ```bash
   pct reboot 110
   ```
   Notwendig aufgrund der Aktualisierungen an `libc6`, `systemd`, `openssl` und `openssh-server`.

## Sicherung und Rücknahme

- **Unabhängiger Zugang:** `jaylab-proxmox3` über WSL-SSH (`pct exec 110`, `pct restore 110`).
- **PBS-Snapshot-Sicherung vor der Änderung:**
  `proxmox-backupserver:backup/ct/110/2026-11-29T12:33:26Z` (Namespace `containerbackup`, Größe `3237062521`).
- **Sicherung der APT-Quellendatei im Container:**
  `/root/influxdb.list.bak-20261129`.
- **Rücknahme:**
  - **Vollständige Wiederherstellung von CT 110 auf den Stand unmittelbar vor dem Update:**
    ```bash
    pct stop 110
    pct restore 110 proxmox-backupserver:backup/ct/110/2026-11-29T12:33:26Z --storage local-lvm --force 1
    pct start 110
    ```
  - **Einzelrücknahme der APT-Quelle in CT 110:**
    ```bash
    cp -a /root/influxdb.list.bak-20261129 /etc/apt/sources.list.d/influxdb.list
    apt-get update
    ```

## Abnahme

| Quelle / Zone | Ziel / Dienst / IP-Version | Erwartet | Gemessen / Beleg |
| --- | --- | --- | --- |
| `proxmox3` | `pct status 110` nach `pct reboot 110` | `status: running` | Bestanden (`status: running`) |
| CT 110 | `/etc/os-release` | `DEBIAN_VERSION_FULL=13.8` | Bestanden (`Debian GNU/Linux 13 (trixie)`, `13.8`) |
| CT 110 | `influxd version` & `influx version` | `v2.10.1` bzw. Paket `2.9.1-1` | Bestanden (`InfluxDB v2.10.1`, `influxdb2-cli 2.9.1-1`) |
| CT 110 | `apt list --upgradable` | Keine offenen Updates | Bestanden (leere Liste) |
| CT 110 | `systemctl is-active influxdb telegraf ssh postfix rsyslog` | Alle `active` | Bestanden (`5× active`) |
| CT 110 | `ss -tlnp \| grep 8086` | `influxd` lauscht auf Port `8086` | Bestanden (`LISTEN 0 4096 *:8086 *:*`, `influxd`) |
| CT 110 | `journalctl -u influxdb -u telegraf -b` | Sauberer Start, alle Shards geladen | Bestanden (`4 / 4` Shards geladen, `InfluxDB started`, `telegraf` mit `inputs.snmp` und `outputs.influxdb_v2` gestartet) |
| CT 110 | `df -h /` | Ausreichender freier Speicherplatz | Bestanden (`3.1G` belegt, `4.4G` frei, `42%` genutzt) |
| Windows Workspace | `pwsh -NoProfile -File scripts/Test-Workspace.ps1` | `0` Fehler | Bestanden |

## Abschluß

- **Aktivierungsstand und Persistenz:** CT 110 läuft nach dem Neustart (`pct reboot 110`) stabil auf Debian `13.8` und InfluxDB `v2.10.1`. Die Paketquelle von InfluxData wird kryptographisch über `/usr/share/keyrings/influxdata-archive.gpg` geprüft.
- **Sicherung und Rücklauf:** Das unmittelbar vor dem Update erstellte PBS-Backup `proxmox-backupserver:backup/ct/110/2026-11-29T12:33:26Z` sowie `/root/influxdb.list.bak-20261129` bleiben als geprüfter Rückweg erhalten.
- **Verbleibende Hinweise und Restbefunde:**
  1. **InfluxDB `2.9+` / `2.10`-Verhaltensänderungen:** Bestehende API-Tokens werden beim Start automatisch gehasht und lassen sich anschließend nicht mehr im Klartext auslesen; die Endpunkte `/health` und `/ready` erfordern ab `2.10.x` Authentifizierung.
  2. **`unattended-upgrades`:** Automatische Sicherheitsupdates sind auf CT 110 weiterhin nicht aktiv (Paketstatus `rc`).
  3. **Alt-Paketrest:** Das frühere Paket `influxdb` (`1.6.7~rc0-1+b5`) liegt noch im Status `rc` (entfernt mit verbliebenen Konfigurationsresten) vor.
  4. **Autostart-Einstellung:** In der Container-Konfiguration ist weiterhin `onboot: 0` gesetzt (Container startet bei einem Neustart von `proxmox3` nicht automatisch).
