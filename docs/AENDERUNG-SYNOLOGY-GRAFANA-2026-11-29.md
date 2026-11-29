# Änderung: Synology DS116 SNMPv3-Anbindung über Telegraf, lokale InfluxDB v2 und Grafana „Synology DashBoard“ (`TIcL1_ezk22`)

## Ergebnis und Umfang

Am 29. November 2026 wurde die Überwachung der Synology DS116 (`192.168.50.1` / `synstation.jaylab.local`, `DSM 7.2-72806`) vollständig über **Telegraf `1.40.4-1`** (SNMPv3 `authPriv` mit SHA/AES) und die lokale **InfluxDB v2** auf `proxmox3` CT 110 (`192.168.40.218:8086`, Bucket `synstation`) an das Grafana-Dashboard **`Synology DashBoard`** (`TIcL1_ezk22`, CT 102, Grafana `13.3.1`) angebunden.

Die ursprüngliche Prüfung hatte ergeben, daß das Bucket `synstation` zwar angelegt war, aber 0 Datenpunkte enthielt, auf keinem Host ein SNMP-Sammler lief, die Grafana-Datenquelle `InfluxDB-DEV` (`4XosR_0nz`) keinen Token-Zugriff auf `synstation` besaß und das Dashboard `TIcL1_ezk22` (v2 aus 2022) fehlerhafte InfluxQL-Abfragen sowie veraltete Panel-Typen (`table-old`, `graph`) und fremde Beispiel-Hosts enthielt.

Geänderter Umfang:

| Komponente | Vorher | Nachher | Ort / Beleg |
| --- | --- | --- | --- |
| Synology DS116 (`192.168.50.1`) | SNMP nicht erreichbar (Timeout auf UDP 161) | SNMPv3 `authPriv` (`jaylab-snmp`, SHA/AES) im DSM aktiv | `DSM 7.2-72806` (Systemsteuerung → Terminal & SNMP) |
| CT 110 (`influxdb`, `proxmox3`) | Nur `influxdb.service`, kein `telegraf` | `telegraf 1.40.4-1` + `snmp 5.9.4+dfsg-2+deb13u1` installiert und aktiv | `/etc/telegraf/telegraf.d/synology.conf`, `/etc/telegraf/telegraf.env` (`0640`, `root:telegraf`) |
| Lokale InfluxDB v2 (`192.168.40.218:8086`) | Bucket `synstation` leer (`0` Measurements) | Scoped Tokens `telegraf-synstation-write` und `grafana-synstation-read`; `7` Measurements aktiv | Bucket `synstation` (`6598326d38fdf95d`) |
| Grafana-Datenquelle (`proxmox` CT 102) | Nur `InfluxDB` (`f7QzURA7k`) und `InfluxDB-DEV` (`4XosR_0nz`) | Neue Flux-Datenquelle **`InfluxDB-Synology`** (`uid: dg5re4bs0a6m8b`) mit Lese-Token auf `synstation` | Grafana API (`/grafana/api/datasources/uid/dg5re4bs0a6m8b`) |
| Dashboard `Synology DashBoard` (`TIcL1_ezk22`) | Version 2 (InfluxQL, `table-old`, `graph`, HTTP 400) | Version 3 (Grafana-13-Panels `stat`/`gauge`/`timeseries` + Flux, `21` Daten-Panels aktiv) | `.local/changes/2026-11-29-synology-grafana/apply-synology-dashboard.ps1` |

Bestehende Datenquellen (`InfluxDB` `f7QzURA7k`, `InfluxDB-DEV` `4XosR_0nz`), das Dashboard `Proxmox [Flux]` (`IfgdXjtnk`), sowie Speicher, Freigaben, iSCSI, SSO und LDAP der Synology blieben unverändert.

## Istzustand und Abhängigkeiten

- **Datenpfad:** Synology DS116 (`192.168.50.1`, Segment `media`) → UDP 161 (SNMPv3 `authPriv`, SHA/AES) → `proxmox3` → `vmbr0` → CT 110 (`influxdb`, `192.168.40.218`, Segment `iot`) → `telegraf.service` → `http://127.0.0.1:8086` (InfluxDB v2, Org `a.j.jay@outlook.de`, Bucket `synstation`) → Caddy/Backend → CT 102 (`grafana`, `192.168.40.248`).
- **Gemessene Synology-Measurements im Bucket `synstation`:**
  - `synology`: Systemstatus, Modell (`DS116`), DSM-Version (`DSM 7.2-72806`), Uptime, Systemtemperatur, Netzteil, System-/CPU-Lüfter, Update-Status, UCD-CPU (`ssCpuUser`, `ssCpuSystem`, `ssCpuIdle`), Load Average (`load1`, `load5`, `load15`), Arbeitsspeicher (`memTotalReal`, `memAvailReal`, `memBuffer`, `memCached`).
  - `synology_disk`: `Disk 1` (`WD20EFRX-68EUZN0`, Status, Temperatur).
  - `synology_raid`: `Volume 1` (Status, freie/gesamte Größe).
  - `synology_storage`: `/volume1` (`hrStorageAllocationUnits`, `hrStorageSize`, `hrStorageUsed`) u. a.
  - `synology_storageio`: `sda` (Lese-/Schreibbytes `storageIONReadX`/`storageIONWrittenX`, IOPS `storageIOReads`/`storageIOWrites`).
  - `synology_net`: `eth0` (`ifHCInOctets`, `ifHCOutOctets`, `ifHighSpeed`).
  - `synology_services`: `CIFS`, `AFP`, `NFS`, `FTP`, `SFTP`, `HTTP/HTTPS`, `TELNET`, `SSH`, `OTHER`.

## Konkrete Änderung

1. **Lokale Geheimnisablage (DPAPI, nicht in Git):**
   - `.local/access/synology/snmpv3.clixml` (`jaylab-snmp`, SHA, AES).
   - `.local/access/synology/influx-telegraf-write.clixml` (nur `write` auf Bucket `synstation`, ID `11b5c646f6123000`).
   - `.local/access/synology/influx-grafana-read.clixml` (nur `read` auf Bucket `synstation`, ID `11b5c646fa523000`).
2. **Telegraf auf CT 110 (`proxmox3`):**
   - Pakete `telegraf` (`1.40.4-1`) und `snmp` (`5.9.4+dfsg-2+deb13u1`) installiert.
   - `/etc/telegraf/telegraf.env` (`chown root:telegraf`, `chmod 640`) über stdin befüllt; Systemd-Drop-in `/etc/systemd/system/telegraf.service.d/env.conf` mit `EnvironmentFile=/etc/telegraf/telegraf.env` angelegt.
   - `/etc/telegraf/telegraf.d/synology.conf` mit `[[outputs.influxdb_v2]]` (`namepass = ["synology*"]` → Bucket `synstation`) und `[[inputs.snmp]]` (SNMPv3 `authPriv` gegen `udp://192.168.50.1:161` mit numerischen OIDs) erstellt.
3. **Grafana-Datenquelle & Dashboard (`proxmox` CT 102):**
   - Datenquelle `InfluxDB-Synology` (`uid: dg5re4bs0a6m8b`, Typ `influxdb`, Flux, `http://influxdb.jaylab.local:8086`, Default-Bucket `synstation`) per Grafana-HTTP-API angelegt.
   - Dashboard `TIcL1_ezk22` über `.local/changes/2026-11-29-synology-grafana/apply-synology-dashboard.ps1` auf Version 3 (`schemaVersion: 41`, 4 Reihen mit 21 Daten-Panels in `stat`, `gauge` und `timeseries`) umgestellt.

## Sicherung und Rücknahme

- **Unabhängiger Zugang:** `jaylab-proxmox3` über WSL-SSH (`pct exec 110`, `pct restore 110`).
- **PBS-Snapshot-Sicherung von CT 110 vor der Änderung:**
  `proxmox-backupserver:backup/ct/110/2026-11-29T11:39:43Z` (Namespace `containerbackup`).
- **Vorher-Stand Grafana-Dashboard:**
  Lokal gesichert unter `.local/changes/2026-11-29-synology-grafana/before-TIcL1_ezk22.json` sowie in der Grafana-Versionshistorie (`TIcL1_ezk22` v2).
- **Rücknahme:**
  - **CT 110 vollständig zurückrollen:**
    ```bash
    pct stop 110
    pct restore 110 proxmox-backupserver:backup/ct/110/2026-11-29T11:39:43Z --storage local-lvm --force 1
    pct start 110
    ```
  - **Nur Telegraf deaktivieren:** `pct exec 110 -- systemctl disable --now telegraf`
  - **Nur Dashboard zurücksetzen:** In Grafana `TIcL1_ezk22` auf Version 2 wiederherstellen bzw. `before-TIcL1_ezk22.json` einspielen; Datenquelle `dg5re4bs0a6m8b` optional löschen.

## Abnahme

| Quelle / Zone | Ziel / Dienst / IP-Version | Erwartet | Gemessen / Beleg |
| --- | --- | --- | --- |
| CT 110 (`192.168.40.218`) | DS116 (`192.168.50.1:161`, SNMPv3 `authPriv` SHA/AES) | Alle Synology-OID-Teilbäume antworten | Bestanden (`DS116`, `DSM 7.2-72806`, `WD20EFRX-68EUZN0`, `/volume1`, `eth0`, StorageIO, CPU/RAM/Services) |
| CT 110 (`telegraf --test`) | Telegraf-SNMP-Input | `RC=0`, alle `synology*`-Measurements | Bestanden (`TEST_RC=0`, `7` Synology-Measurements) |
| CT 110 (`systemctl restart telegraf`) | `telegraf.service` & `influxdb.service` Persistenz | `active`, `enabled`, frischer Datenpunkt nach Neustart | Bestanden (`telegraf_active=active`, `telegraf_enabled=enabled`, `influxdb_active=active`, neuer Meßwert nach Neustart in `synstation`) |
| Grafana CT 102 → CT 110 | `InfluxDB-Synology` (`dg5re4bs0a6m8b`) Health | `status: "OK"` (`1 buckets found`) | Bestanden |
| Windows API (2×) | `POST /grafana/api/ds/query` auf alle `21` Daten-Panels von `TIcL1_ezk22` | `status=200` und nicht-leere Ergebnisse in beiden Läufen | Bestanden (`ALL_PANELS_PASS=True` in Lauf 1 und Lauf 2) |
| Regression Grafana | `InfluxDB-DEV` (`4XosR_0nz`) Health & `Proxmox [Flux]`-Abfrage | `status: "OK"`, `status=200` | Bestanden (`1 buckets found`, `28` Frames) |
| Negativtest (anonym) | `https://grafana.jaylab.org/grafana/api/search` | `HTTP 401` | Bestanden (`HTTP_STATUS=401`) |
| Windows Workspace | `pwsh -NoProfile -File scripts/Test-Workspace.ps1` | `0` Fehler | Bestanden |

## Abschluß

- **Aktivierungsstand:** Produktiv aktiv. Telegraf `1.40.4-1` auf CT 110 sammelt alle 30 Sekunden per SNMPv3 (`authPriv`) von `192.168.50.1` und schreibt in das lokale InfluxDB-v2-Bucket `synstation`. Grafana (`TIcL1_ezk22` v3) liest über die neue Flux-Datenquelle `InfluxDB-Synology` (`dg5re4bs0a6m8b`).
- **Offener Restbefund:**
  1. Eine angemeldete Browser-Sichtprüfung des gerenderten Dashboards unter `https://grafana.jaylab.org/grafana/d/TIcL1_ezk22/synology-dashboard` steht durch den Betreiber noch aus (alle 21 Panel-Abfragen wurden automatisiert in zwei Läufen gegen `/grafana/api/ds/query` verifiziert).
