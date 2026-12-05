# Jaylab

Dieser Workspace begleitet die schrittweise Überarbeitung des bestehenden
Heimnetzes hinsichtlich Sicherheit und Zuverlässigkeit. Proxmox/LXC, dnsmasq,
nftables, programmierbare Cisco-Switches und das Fritz-WLAN bleiben der Ausgangspunkt.
Die Segmentierung soll mit getrennten physischen Ethernet-Pfaden ohne VLANs erfolgen.

## Einstieg

| Datei | Zweck |
| --- | --- |
| [AGENTS.md](AGENTS.md) | Dauerhafte Arbeitsregeln für Agenten |
| [Architektur](docs/ARCHITEKTUR.md) | Betreiberangaben, Dateibestand, Grenzen und offene Fragen |
| [Internet, Domain und Tunnel](docs/INTERNET-DOMAIN-TUNNEL.md) | Feste Vodafone-Adressen, IPv6-/59, jaylab.org und Prüfplanung für cloudflared |
| [Inventar](inventory/infrastruktur.json) | Maschinenlesbare Geräte, Segmente und sechs noch zuzuordnende Ports |
| [Raspberry Pi pi-monitor](docs/RASPBERRY-PI-MONITOR.md) | Live-Bestand, Icinga-Empfehlung und Vorschlag für die Monitorzone |
| [Ziele](docs/ZIELE.md) | Prioritäten, Abhängigkeiten und überprüfbare Abschlußkriterien |
| [Erster Überarbeitungsschritt](docs/ERSTER-UEBERARBEITUNGSSCHRITT.md) | Live belegter Handlungsbedarf und U01: Verwaltung gegenüber IoT und Gästen schützen |
| [IPv6-Korrektur](docs/IPV6-AMAZON-MUSIC.md) | Behobene Router-/DNS-Ankündigungen, bestätigte Amazon-/Netflix-Funktion und verbleibende IPv6-Arbeit |
| [Befunde](docs/BEFUNDE.md) | Erste Risiken aus den Dateien; noch kein vollständiges Live-Audit |
| [Netzfreigaben](docs/NETZFREIGABEN.md) | Entwurf der Verkehrsregeln und ihrer Abnahme |
| [Betrieb](docs/BETRIEB.md) | Bestandsaufnahme, Deployment und Wiederherstellung |
| [Zugangsbericht](INFRASTRUKTUR-ZUGAENGE.md) | Messungen vom 31. Oktober, 1. und 29. November 2026 |
| [Zugangseinrichtung](docs/ZUGANGSEINRICHTUNG.md) | Geprüfte Verwaltungszugänge zu allen 13 inventarisierten Komponenten |
| [Automatisierungszugänge](docs/AUTOMATISIERUNG-ZUGAENGE.md) | Node-RED, MQTT, InfluxDB und geprüfter Bosch-SHC-API-Zugang |
| [Zigbee2MQTT und Funkempfang](docs/ZIGBEE2MQTT-ZUGANG-UND-EMPFANG.md) | Wiederhergestellter MQTT-Zugang, Frontend, Gerätebestand und begrenzter Live-Empfangstest |
| [HTTPS-/Split-DNS-/SSO-Prüfung](docs/PRUEFUNG-HTTPS-SPLIT-DNS-SSO.md) | Anwendbarkeit des Implementierungsplans, Live-Bestand und ergänzte Authentik-Planung |
| [HTTPS Phase 0](docs/PHASE0-HTTPS-SPLIT-DNS-SSO.md) | Aktuell bestätigter Bestand, Ressourcen und verbleibende Prüfungen vom 15. November 2026 |
| [HTTPS-Pilot](docs/PILOT-HTTPS-SPLIT-DNS.md) | Aktivierter Caddy-/DNS-Pilot, HTTPS-Abnahme, PBS-Restore und Rückweg |
| [Grafana-HTTPS](docs/AENDERUNG-GRAFANA-HTTPS-2026-11-15.md) | Wiederanlauf des vorhandenen Grafana, erneuertes Backend-TLS und lokale Proxyroute |
| [Synology HTTPS & SSO](docs/AENDERUNG-SYNOLOGY-HTTPS-SSO-2026-11-15.md) | DSM 7.1.1 mit Caddy-HTTPS, Authentik-OIDC, LDAP-Outpost und Schnelldiagnose |

Die fünf projektspezifischen Skills liegen in `.agents/skills/`. Diese Ablage
entspricht dem von der [offiziellen OpenAI-Dokumentation beschriebenen Aufbau](https://developers.openai.com/blog/skills-agents-sdk).
Ob die laufende Sitzung neu hinzugefügte Skills sofort in ihrer Auswahl zeigt,
muß in der jeweiligen Sitzung geprüft werden; die Dateien sind auch unmittelbar lesbar.

## Lokale Prüfung

```powershell
pwsh -NoProfile -File scripts/Test-Workspace.ps1
```

Diese Prüfung arbeitet ohne Netzverbindungen. Sie prüft Inventarkonsistenz,
Skill-Metadaten, Verweise und PowerShell-Syntax. Sie bewertet keine laufende Firewall.

Für eine ausdrücklich gewünschte, lesende TCP-Prüfung der inventarisierten Ziele:
In PowerShell 7 vom Repository-Stamm aus ausführen.

```powershell
& ./scripts/Test-InfrastrukturZugang.ps1 -DeviceId cisco16,cisco8,cisco162
```

Ausgabe ist ein JSON-Protokoll mit UTC-Zeit, Ziel und Ergebnis. Das Skript
verwendet keine Zugangsdaten, verändert keine Geräte und bestätigt keine Anmeldung.
Ein Netzverbot der Ausführungsumgebung ist kein Nachweis für einen Gerätefehler.

## Nächster Arbeitsschritt

Der Betreiber hat [U01](docs/ERSTER-UEBERARBEITUNGSSCHRITT.md) zurückgestellt.
Unter **Z05** wurde die [erste IPv6-Korrektur](docs/IPV6-AMAZON-MUSIC.md)
aktiviert und geprüft. Amazon-Music-Suche und Netflix im WLAN `papalapap`
funktionieren laut anschließender Bestätigung des Betreibers wieder. Weitere
IPv6-Routen-/RA-Fragen bleiben dokumentiert; Z05 ist deshalb noch in Arbeit.
Der Zugangsteil von Z01 und die lokale NIC-/Bridge-/LXC-Zuordnung sind
nachgewiesen; externe Netzpfade bleiben teilweise offen. Z09 behandelt den
festen Dual-Stack-Anschluß und den bestehenden Cloudflare-Tunnel.
