# Wiederherstellung der Synstation-CIFS-Speicher

Stand: 29. November 2026, etwa 14 Uhr MEZ. Auftrag: Ursache der ausgefallenen
Proxmox-Speicher `synstation-backup` und `synstation-images` prüfen und die
Anbindung reparieren.

## Befund

Am 28. November um 20:28:14 protokollierten die drei Proxmox-Knoten
`STATUS_LOGON_FAILURE`. Beide Speicher verwenden den lokalen Synology-Benutzer
`proxsyn` und die Freigaben `proxmoxbackup` beziehungsweise `proxmoxiso` auf
`192.168.50.1`. Die zeitliche Nähe zur LDAP-Umstellung belegt für sich keine
Ursache. Der konkrete Auslöser der damaligen Anmeldefehler ist nicht geklärt.

Bei der Untersuchung am 29. November meldete Proxmox beide Speicher inaktiv;
SMB3-Verhandlungen wurden abgebrochen. Die wirksame Synology-Konfiguration
beschränkte Minimum und Maximum auf SMB1 und setzte `encrypt passwords=no`.
Die Datei `/etc/samba/smb.conf` trug den Zeitstempel 28. November 20:36:50;
wer oder was diese Werte setzte, ist nicht belegt. Das Synology-`testparm`
zeigte die beiden Freigaben aus der separaten Share-Datei. Die Synology-ACLs
enthielten für `proxsyn` weiterhin Schreib- und Leserechte. Das Konto war
lokal, vorhanden und nicht abgelaufen.

## Änderung und Rückweg

- DSM: minimale SMB-Version auf SMB2 und maximale Version auf SMB3 gesetzt;
  DSM startete den SMB-Dienst neu. SMB3-Verhandlung gelang daraufhin, die
  Anmeldung blieb zunächst erfolglos.
- Den verbliebenen Eintrag `encrypt passwords=no` in `/etc/samba/smb.conf`
  auf `yes` gesetzt. Der Kandidat wurde zuvor mit dem installierten Synology-
  `testparm -sv` geprüft; die Konfiguration wurde anschließend mit
  `smbcontrol smbd reload-config` geladen. Die bisherigen Proxmox-Kennwörter
  und Freigabe-ACLs wurden nicht verändert. Die Anmeldung als `proxsyn` gelang.
- Vorherige Konfiguration und Samba-Verzeichnis einschließlich sensibler Daten
  liegen auf dem Verwaltungsrechner geschützt unter
  `.local/access/credentials/synstation-cifs-before-20261129.tar.gz`;
  der unmittelbar vorherige Stand vor der zweiten Änderung liegt auf der
  Synstation unter `/tmp/jaylab-cifs-repair/smb.conf.before`. Der lokale
  [Änderungsentwurf](../.local/changes/2026-11-29-synstation-cifs/aenderungsentwurf.md)
  enthält Ablauf und Rückweg. Die vollständige Sicherung nicht pauschal
  zurückspielen: betroffene Werte gezielt vergleichen und wiederherstellen.
- Auf den alten CIFS-Verbindungen blieben Schreibanforderungen hängen. Ein
  separat aufgebauter SMB3.1.1-Mount bestand einen Schreibtest. Die betreffenden
  Samba-Clientsitzungen wurden gezielt geschlossen und die Mounts auf jedem
  Knoten regulär aus- und durch Proxmox wieder eingehängt.
- VM 115 (PBS) auf `proxmox3` hatte zwei ISO-Dateien aus `synstation-images`
  geöffnet; im PBS-Gast war keines der optischen Laufwerke eingehängt. Beide
  Medien wurden mit `qm set` vorübergehend entfernt und anschließend mit den
  ursprünglichen ISO-Pfaden und Größen wieder eingelegt. QEMU und die
  VM-Konfiguration zeigen beide Medien wieder; die Systemplatte blieb aktiv.

## Abnahme und offene Punkte

Auf `proxmox`, `proxmox2` und `proxmox3` zeigen beide Speicher `active` und
SMB 3.1.1. Für jede der sechs Knoten-/Freigabekombinationen wurde eine eigens
angelegte Testdatei geschrieben, gelesen und gelöscht. Abgebrochene Testdateien
und der temporäre Testmount wurden entfernt. PBS-Dienste meldeten `active`;
DSM und SSH waren erreichbar. `testparm` zeigt weiterhin SMB2 bis SMB3 und
`encrypt passwords=yes`. Eine erneute Änderung der DSM-SMB-Einstellungen kann
den direkt korrigierten Samba-Wert überschreiben; nach solchen Änderungen die
wirksame Konfiguration und Anmeldung erneut prüfen. Ein weiterer SMB-Neustart
wurde nicht als Persistenztest durchgeführt, um die produktiven Sitzungen nicht
nochmals zu unterbrechen.

Während der Störung war die Synstation stark E/A-belastet; die Last sank nach
Reparatur deutlich. DSM zeigte Volume 1 mit Warnung und rund 90 Prozent
Belegung; der SMART-Gesamtstatus lautete OK. Außerdem meldeten Proxmox-Knoten
Zeitüberschreitungen für zusätzliche IPv6-iSCSI-Portale, während eine
IPv4-iSCSI-Sitzung bestand. Das ist kein Nachweis für einen vollständig intakten
iSCSI-Datenpfad und bleibt eine getrennte Prüfung. Die anfangs beobachteten
SNMPv3-Authentisierungsfehler wurden ebenfalls nicht behoben. Firewall,
Routing und iSCSI-Konfiguration wurden nicht geändert.
