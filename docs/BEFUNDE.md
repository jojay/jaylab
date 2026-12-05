# Erste Befunde aus dem Dateibestand

Stand: 29. November 2026. Dies ist eine erste Durchsicht, kein vollständiges
Live-Sicherheitsaudit. Die folgenden Punkte sind im Repository sichtbar;
ob sie produktiv wirksam sind, muß anhand der laufenden Konfiguration geprüft werden.
Die Live-Befunde B13–B17 stammen aus der lesenden Aufnahme vom 1. November,
B18–B19 aus der Aufnahme von `pi-monitor` am 29. November 2026. Umfang und
Grenzen der früheren Aufnahme stehen im
[ersten Überarbeitungsschritt](ERSTER-UEBERARBEITUNGSSCHRITT.md).

| ID | Gewicht | Fundstelle | Befund und nächste Prüfung |
| --- | --- | --- | --- |
| B01 | hoch | `router/nftables/nftables.nft`, `chain forward` | Frühes `ip saddr 192.168.0.0/18 ip daddr 192.168.0.0/18 accept` erlaubt breit internen Verkehr in dieser Chain. Frühere Hooks können einzelne Pakete verwerfen; dennoch kein belastbarer Nachweis enger Segmentregeln. Vollständigen Paketpfad und Sollmatrix prüfen. |
| B02 | hoch | dieselbe Datei, `table ip filter` | Diese Tabelle betrifft IPv4. dnsmasq verteilt zugleich IPv6. Weitere aktive ip6-/inet-/bridge-Regeln und Proxmox-Firewall sind unbekannt; IPv6-Isolation gesondert nachweisen. |
| B03 | hoch | `router/nftables/synch*.sh` und dnsmasq/stubby `synch.sh` | Direktes Überschreiben, Neustarts, feste fremde Schlüsselpfade und fehlender zuverlässiger Abbruch; nftables-Skripte führen `conntrack -F` aus. Vor Deployment neu entwerfen. |
| B04 | hoch | `router/nftables/nftables-failsafe*.nft` | Dateien beginnen mit `/usr/sbin/fs`; weitere Inhalte sind ungeprüft. Der Dateiname ist kein Wiederherstellungsnachweis. Nicht als Rückweg verwenden. |
| B05 | falsche Routerrolle behoben | `router/dnsmasq/dnsmasq.conf`, CT 101 | Vorher hohe RA-Priorität und konfigurierte Lifetime 65535, auf dem Netz 9000 Sekunden, trotz ausgeschalteter Weiterleitung. Jetzt Router-Lifetime null und erreichbare Link-Local-DNS-Adressen. Amazon Music und Netflix nach Korrektur vom Betreiber bestätigt; weitere RA-/Routenfragen siehe [IPv6-Protokoll](IPV6-AMAZON-MUSIC.md). |
| B06 | mittel | dnsmasq-Konfiguration und `router/stubby/stubby.yml` | dnsmasq nutzt öffentliche Upstreams; Stubby-Anbindung ist auskommentiert. Stubby nennt dieselben lokalen Adressen ohne abweichenden Port. Möglicher Listenerkonflikt, sofern beide Dienste dort laufen. Listener und gewünschte Resolverkette aufnehmen. |
| B07 | mittel | dnsmasq-Konfiguration und `README_ULA_IPv6.md` | README nennt `fd00:*`, Konfiguration `fd38:21a1:1b97:*`; Bereichs- und Sicherheitsbeschreibungen weichen ebenfalls ab. Dokumentation erst nach Istabgleich berichtigen. ULA allein beweist keine Isolation. |
| B08 | mittel | `router/nftables/nftables.nft`, SSH-Kommentar in `prerouting` | `ip protocol 22` prüft eine IP-Protokollnummer, keinen TCP-Zielport 22. Regeln auf beabsichtigte Semantik und übrige Filterpfade prüfen. |
| B09 | behoben: Zugänge | [Zugangsbericht](../INFRASTRUKTUR-ZUGAENGE.md) | Administrative Anmeldung für alle 13 inventarisierten Komponenten mit geprüften Hostschlüsseln bzw. bestätigten Zertifikaten nachgewiesen; siehe [Einrichtungsstand](ZUGANGSEINRICHTUNG.md). Portzuordnung, Netzpfade und weitergehende Absicherung bleiben eigene Prüfziele. |
| B10 | hoch | Betreiberangabe und dnsmasq-Schnittstellen | Sechs physische Ports stehen sechs logischen Segmenten und einem noch ungeklärten Internet-Uplink gegenüber. Vor Architekturänderung Portbudget und gemeinsame Layer-2-Pfade klären. |
| B11 | mittel | DHCP-Datei und Betreiberangabe | Mehrere Repeater-Namen und MACs im Bestand, laut Betreiber zwei Geräte. Aktuelle Geräteidentität und Mesh-Verkabelung aufnehmen, keine Gerätezahl aus MAC-Einträgen ableiten. |
| B12 | hoch | Live-Aufnahme per vertrauenswürdigem Clusterzugang | CT 101 (DNS) und CT 103 (Firewall) verwenden denselben Ed25519-Hostschlüssel. Getrennte Geräteidentitäten mit Rücksicht auf bestehende Clientbindungen herstellen. |
| B13 | kritisch, live belegt | CT 103, laufender Regelsatz und `/etc/nftables.conf` | Bedingungsloses Accept in INPUT/FORWARD, Policy accept und aktive IPv4-/IPv6-Weiterleitung; nur IPv4-NAT, keine IPv6-Filter. Dienst lädt den offenen persistenten Bestand. Eingrenzung gilt für diesen Netzraum; andere Filterpfade gesondert prüfen. |
| B14 | hoch, teilweise behoben | CT 101, IPv6-Adressen und Routen | Derselbe öffentliche /64 auf fünf Schnittstellen und gemeinsame RA-Router live belegt. Falsche eigene Standardrouter-Ankündigungen inzwischen zurückgezogen; statische Default-Route zum Firewall-LXC ohne IPv6-Internetroute und gemeinsame externe Pfade bleiben offen. Siehe [IPv6-Protokoll](IPV6-AMAZON-MUSIC.md). |
| B15 | hoch, live belegt | proxmox2, Bridge-Lerntabellen | Dieselbe fremde Router-MAC über alle sechs physischen NICs gelernt. Externe Switch-/Mesh-Pfade und mögliche Schleifen prüfen; sechs Host-Bridges beweisen keine sechs getrennten Broadcast-Domänen. |
| B16 | hoch, live belegt | CT 101, Netzraumfilter und Listener | Keine nftables-/Legacy-Filter; SSH auf allen IPv4-/IPv6-Adressen, DNS auch auf globalen IPv6-Adressen. Verwaltung am direkt mehrfach angebundenen DNS-LXC schützen; Internet-Erreichbarkeit/Rekursion noch nicht geprüft. |
| B17 | hoch, live belegt | proxmox2, Adressen und Routen | Admin-Adressen auf allen sechs Bridges; Default-Route über vmbr1 zum Firewall-Adminziel auf vmbr0. Proxmox-Hostfilter aktiv. Vor Bereinigung Clusterabhängigkeiten und Verwaltungsrückwege nachweisen. |
| B18 | hoch, live belegt | pi-monitor, `eth0`, IPv6-Routen ([Aufnahme](RASPBERRY-PI-MONITOR.md)) | IPv4 `192.168.60.165` liegt nach dem Dateibestand im Gäste-Subnetz. Live wurden globale IPv6-Routen und eine Route für `fd38:21a1:1b97:10::/64` (Admin-Präfix) per RA beobachtet; die zugehörige Adresse erschien nur in einer Momentaufnahme. Mehrere IPv6-RDNSS-Adressen sind eingetragen. RA-Quellen und Layer-2-Zuordnung ermitteln; IPv4-Subnetz allein belegt keine Gäste-Isolation. |
| B19 | hoch, live belegt | pi-monitor, SSH und lokaler Filter ([Aufnahme](RASPBERRY-PI-MONITOR.md)) | SSH lauscht auf IPv4 und IPv6; eine globale IPv6-Adresse ist vorhanden. `PasswordAuthentication no`, `PubkeyAuthentication yes`; lokales nftables ist inaktiv und der Regelsatz leer. Der Betreiber meldet noch keine einschränkenden zentralen nftables-Regeln. Externe Erreichbarkeit wurde nicht geprüft; SSH vor einer Zonenaktivierung auf Verwaltungsquellen begrenzen und IPv4/IPv6 getrennt abnehmen. |

Die Durchsicht ändert keine dieser Konfigurationen. Bei weiteren Arbeiten
Beobachtung, Auswirkung, Gegenprüfung und Behebung getrennt dokumentieren.

Technische Referenzen für die Prüfung: [nft-Handbuch](https://netfilter.org/projects/nftables/manpage.html)
zu Adreßfamilien, Protokollausdrücken und Prüfmodus sowie
[dnsmasq-Handbuch](https://thekelleys.org.uk/dnsmasq/docs/dnsmasq-man.html)
zu Syntaxprüfung, Listenern und Router Advertisements. Installierte Versionen
können andere Fähigkeiten besitzen; deren Handbuch zusätzlich prüfen.
