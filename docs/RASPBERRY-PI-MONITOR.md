# Raspberry Pi pi-monitor: Bestand, Icinga und Netzwerkzone

Stand: 29. November 2026. Die Aufnahme erfolgte lesend über SSH aus WSL.
Der Hostschlüssel wurde mit `StrictHostKeyChecking=yes` gegen den vorhandenen
WSL-Bestand geprüft. Es wurden weder Software installiert noch Netz- oder
Systemeinstellungen geändert.

## Live-Bestand

| Merkmal | Befund |
| --- | --- |
| Gerätename / Benutzer | `pi-monitor` / `jay` |
| Modell | Raspberry Pi Model B Rev 2, live aus `/proc/device-tree/model` |
| CPU / Architektur | ein ARMv6-kompatibler Kern, 700 MHz; Kernel `armv6l`, Debian-Architektur `armhf` |
| Arbeitsspeicher | 426 MiB vom laufenden System ausgewiesen |
| Betriebssystem | Raspbian GNU/Linux 13 (trixie), Kernel `6.18.50+rpt1` |
| Speicher | microSD `mmcblk0`, 7,4 GiB; Root ext4 6,8 GiB, davon 4,4 GiB frei; Boot FAT 505 MiB |
| Schnittstelle | `eth0`, MAC `b8:27:eb:37:30:67`; NetworkManager aktiv |
| IPv4 | `192.168.60.165/24`, dynamisch per DHCP; Standardrouter `192.168.60.3`, DNS `192.168.60.6` |
| SSH | Dienst aktiv und aktiviert; TCP 22 lauscht auf `0.0.0.0` und `::`; Kennwortanmeldung aus, Schlüsselanmeldung an |
| Lokale Firewall | nftables-Dienst inaktiv; `nft list ruleset` lieferte einen leeren Regelsatz |
| Icinga | nicht installiert; APT bietet `icinga2 2.14.6-1+deb13u1` für `armhf` an |
| cloud-init | Status `done`, erweitert `degraded`; Warnung: Modul `cc_netplan_nm_patch` fehlt, keine cloud-init-Fehler gemeldet |

Der DHCP-Snapshot des Betreibers und `ip addr` stimmen bei IPv4-Adresse und
MAC überein. Eine dauerhafte DHCP-Reservierung für diese MAC ist im
Repository-Bestand nicht vorhanden; `192.168.60.165` daher als aktuelle,
nicht als feste Adresse behandeln.

### IPv6- und Zonenbefund

`eth0` hat eine globale Adresse aus `2a02:908:c250:9d00::/64` sowie
ULA-Adressen aus `fd4d:b7b5:44d3::/64`. Die Routen enthalten außerdem das
öffentliche `/59` und die per Router Advertisement gelernte Route
`fd38:21a1:1b97:10::/64`, die im Inventar dem Verwaltungsnetz zugeordnet ist.
Eine erste Momentaufnahme zeigte auch eine Adresse aus diesem Verwaltungs-ULA;
bei einer kurz darauf erfolgten Abfrage fehlte die Adresse, die Route blieb
jedoch sichtbar. Die Herkunft und Gültigkeit dieser Ankündigung sind ungeklärt.

`/etc/resolv.conf` enthält neben dem DNS-Server `192.168.60.6` mehrere
IPv6-Link-Local-Adressen als Resolver. Die Quelle der RDNSS-Angaben wurde
nicht bestimmt. Zusammen mit der IPv4-Adresse im Gäste-Subnetz ist das kein
Nachweis einer sauber abgegrenzten Gästezone. Broadcast-Domäne, RA-Absender
und physischer Anschluß bleiben zu ermitteln. Die externe Erreichbarkeit der
globalen IPv6-Adresse wurde nicht getestet.

Der SSH-Dienst ist auf IPv4 und IPv6 gebunden. Auf dem Pi selbst gibt es keine
nftables-Regeln; der Betreiber meldet auch für den zentralen Firewallpfad noch
keine einschränkenden Regeln. Das belegt keine externe Erreichbarkeit, macht
aber eine gezielte Begrenzung auf Verwaltungsquellen vor der Zonenaktivierung
notwendig.

### Vorhandener Icinga-DHCP-Eintrag

[dhcphosts.conf](../router/dnsmasq/dhcphosts.conf) enthält bereits den Namen
`icinga` mit einer anderen MAC (`b2:5b:fa:5d:cc:0b`) und dem Segmenttag `iot`.
Laut [dnsmasq-README](../router/dnsmasq/README.md) wurde dieser ältere Eintrag
vom Server übernommen; seine aktuelle Gerätezuordnung ist nicht geprüft. Er
darf nicht ohne Bestandsprüfung auf `pi-monitor` umgebogen werden.

## Empfehlung für Icinga

**Empfehlung:** Den Pi nach Klärung der Monitorzone als eigenständigen
Icinga-2-Master/Core für eine kleine Zahl von Zielen verwenden. Das
Raspbian-Repository bietet ein passendes `armhf`-Paket. Paketverfügbarkeit ist
noch kein Installations- oder Laufzeittest; vor dem Rollout sind CPU-,
Speicher- und SD-Kartenlast mit der vorgesehenen Prüfzahl zu messen.

Auf diesem Pi keine Icinga-Weboberfläche und keine zusätzlichen
Datenbank-/Historienkomponenten betreiben. Der einzelne ARMv6-Kern, 426 MiB
vom System ausgewiesener Speicher und die 7,4-GiB-SD-Karte lassen für den
vollständigen Stack zu wenig Reserve und erhöhen die Bedeutung von Schreiblast
und Wiederherstellung.
Zunächst nur den Icinga-2-Kern mit begrenzten Prüfintervallen, Logrotation und
gesicherter Konfiguration vorsehen. Eine Weboberfläche und längere
Zeitreihenaufbewahrung wären ein eigener Dienst auf passender Hardware; dessen
Abhängigkeit vom Proxmox-Netz ist gesondert zu berücksichtigen.

Für Linux-Ziele ist ein Icinga-Agent mit TLS und API-Verbindung auf TCP 5665
vorzuziehen, mit einzeln freigegebenen Agenten und festgelegter
Verbindungsrichtung. Netzwerkgeräte ohne Agent erhalten nur die tatsächlich
benötigten Einzelprüfungen, etwa ICMP, HTTPS oder SNMPv3. Keine allgemeinen
SSH-Administrationsschlüssel oder privilegierten Zugangsdaten im Monitor
hinterlegen.

## Entscheidungsvorschlag zur Netzwerkzone

**Zielplatzierung: eigene, physisch getrennte Monitorzone ohne VLANs.**
Der Monitor ist ein hochprivilegierter Beobachtungspunkt, weil er Verbindungen
zu Zielen in mehreren Zonen aufbaut. Er gehört deshalb weder in das Gäste- noch
in das IoT-Netz und sollte nicht als breit berechtigter Rechner im
Verwaltungsnetz laufen.

Die derzeitige IPv4 `192.168.60.165` liegt im Gäste-Subnetz des Dateibestands.
Die IPv6-Routen und Resolverankündigungen sind jedoch nicht eindeutig einer
Zone zuzuordnen. Damit ist der aktuelle physische Pfad nicht als isolierte
Gästezone bestätigt. Ein Eintrag für eine neue Monitorzone darf erst erfolgen,
wenn Kabel, Switch-Gegenport, Proxmox-NIC, Bridge und Firewallpfad belegt sind.
Die sechs Host-NICs sind den Bridges zugeordnet, aber Switch-Gegenports,
Kabelwege und Zonen nicht vollständig belegt; ein freier Port ist nicht
nachgewiesen. Keine VLAN-, Trunk- oder gemeinsame Bridge-Lösung als Ersatz
annehmen.

Bis dieser Pfad und die Regeln geklärt sind, keine Icinga-Prüfungen über
Zonengrenzen aktivieren. Nach Platzierung eine DHCP-Reservierung und einen
eindeutigen DNS-Namen auf Basis der tatsächlichen Schnittstelle einrichten.
Die bisherige Gästeadresse nicht als feste Monitoradresse übernehmen.

### Freigabenentwurf für die spätere Zonenplanung

| Quelle | Ziel | Vorgesehene Freigabe |
| --- | --- | --- |
| Benannte Verwaltungsgeräte | pi-monitor | SSH TCP 22; kein Zugriff aus Gäste-/IoT-Netzen oder aus dem Internet |
| Benannte Linux-Agenten | pi-monitor | TLS/API TCP 5665 nur für die eingetragenen Agenten und nur in der gewählten Verbindungsrichtung |
| pi-monitor | Einzelne Prüfziele | Je Ziel nur benötigter Dienst/Port; ICMP, HTTPS, DNS oder SNMPv3 nicht pauschal für ganze Netze öffnen |
| pi-monitor | DNS, Zeit, Paketquellen und Benachrichtigungsziele | Nur konkret festgelegte Resolver, Zeitquelle, Update-Endpunkte und Meldewege |
| Sonstige Quellen/Ziele | Monitor- und andere Zonen | Neue Verbindungen standardmäßig verweigern; IPv4 und IPv6 gleichwertig prüfen |

Die API darf nicht aus dem Internet erreichbar sein. Rückverkehr bestehender
Verbindungen ersetzt keine Freigabe für neue Verbindungen. Direkte Layer-2-Wege,
IPv6-Routerankündigungen und Proxmox-Firewallregeln müssen in die
Abnahme einbezogen werden. Für jede Ausnahme sind Quelle, Ziel, Protokoll,
Port und Zweck einzeln zu dokumentieren; danach positive und negative Tests
aus echten Zonen durchführen.

## Vor einem Rollout noch zu klären

1. Tatsächlicher Switchport, physischer Pfad, Broadcast-Domäne und ein
   möglicher, wirklich freier oder neu zugeordneter Port für die Monitorzone.
2. RA- und RDNSS-Quellen auf `eth0` sowie Bedeutung der globalen IPv6-Routen.
3. Aktueller Besitzer des älteren DHCP-Eintrags `icinga` im IoT-Segment.
4. Anzahl und Art der Prüfziele, Prüfintervalle, Aufbewahrung und
   Benachrichtigungsweg.
5. Paket- und Laufzeittest des Icinga-2-Kerns auf genau diesem ARMv6-System.

Bis dahin ist dies eine Bestandsaufnahme und ein Entwurf, keine Freigabe für
Installation oder Änderungen an DHCP, IPv6-RA, nftables oder Switchports.
