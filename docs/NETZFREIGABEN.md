# Entwurf der Netzfreigaben

Stand: 1. November 2026, ergänzt um den Pi-Monitor-Entwurf vom 29. November.
Diese Matrix ist eine Zielrichtung zur Überarbeitung, keine Beschreibung der
aktuell wirksamen Regeln und keine Deployment-Freigabe. Vor Implementierung
echte Quellgeräte, Ziele, Ports und Abhängigkeiten aufnehmen.

| Quelle | Ziel | Vorgesehener Umfang | Abnahme |
| --- | --- | --- | --- |
| Bestimmte Verwaltungsgeräte im Adminnetz | Proxmox, PBS, Firewall, DNS, Cisco, Fritz-Verwaltung | Nur benötigte Verwaltungsdienste, nachgewiesene Benutzer/Rechte | Anmeldung möglich; dieselben Dienste aus IoT/Gast nicht erreichbar |
| Jede berechtigte Zone | Ihr DNS-/DHCP-Dienst, Router und ggf. Zeitdienst | Notwendige Namensauflösung, Adreßbezug und IPv6-Netzfunktionen; keine pauschale Dienstfreigabe | Frischer Client erhält richtige Adresse, DNS und Default-Route; fremde Zone nicht angeboten |
| Familie / General | Internet | Nach erhobenem Bedarf; lokales Routing nicht pauschal freigeben | Normale Nutzung funktioniert, Verwaltungszugriffe bleiben gesperrt |
| IoT | Internet / definierte interne Dienste | Einzelne begründete Abhängigkeiten | Erlaubter Dienst funktioniert; neue Verbindung zur Verwaltung und zu anderen Zonen scheitert |
| Familie | Drucker / benötigte Medien- und IoT-Dienste | Konkrete Geräte und Dienste; Discovery gesondert begründen | Nutzfunktion funktioniert, benachbarte Dienste bleiben gesperrt |
| Bestimmter Anwendungsdienst | Synstation / Datendienst | Nur benötigtes Ziel und Protokoll; z. B. tatsächlichen Paperless-SMB-Pfad prüfen | Anwendung funktioniert; anderes IoT-Gerät erreicht Datenfreigabe nicht |
| Gäste | Internet und erforderliche Netzdienste | Kein Zugriff auf interne Geräte oder Verwaltungsoberflächen | Internet funktioniert; interne Ziele über IPv4 und IPv6 gesperrt |
| Benannte Icinga-Agenten | pi-monitor in eigener Monitorzone | TCP 5665/TLS nur in der festgelegten Agent-zu-Master-Richtung und nur von eingetragenen Agenten | Agentenidentität wird geprüft; andere Quellen erreichen die API nicht |
| pi-monitor in eigener Monitorzone | Benannte Prüfziele in anderen Zonen | Nur je Ziel benötigte Prüfprotokolle und -ports, z. B. ICMP, HTTPS oder SNMPv3; keine pauschale Zonenerlaubnis | Jede Ausnahme ist adress- und portgenau; erlaubte und verbotene Verbindungen sind über IPv4 und IPv6 geprüft |
| Bestimmte Verwaltungsgeräte | pi-monitor | SSH TCP 22 zur Administration | Kein SSH-Zugriff aus Gäste-, IoT- oder Internetpfaden |
| Nachgewiesener cloudflared-Connector | Cloudflare-Tunnelendpunkte | Ausgehend benötigter Tunneltransport, DNS und belegte Betriebsabhängigkeiten; Protokoll und aktuelle Ziele vor Rollout bestimmen | Tunnel und Wiederverbindung funktionieren; kein pauschaler Internetzugriff daraus abgeleitet |
| Nachgewiesener cloudflared-Connector | Internes Ziel von dfderp.jaylab.org | Nur ermittelter Dienst mit konkreter Adresse und Port; Ziel noch offen | Anwendung funktioniert; andere Dienste und Verwaltungsziele bleiben gesperrt |
| Internet | Interne Netze | Keine neuen eingehenden Verbindungen ohne einzeln beauftragten Dienst | Externe Gegenprüfung; Fritzbox-Freigaben, IPv6 und Tunnel berücksichtigen |
| Zonen untereinander, sonstiger Verkehr | Andere Zone | Standardmäßig verweigern | Gezielte Negativtests für jede relevante Grenze |

Für jede konkrete Ausnahme Quelle, Eingangs-/Ausgangsschnittstelle, Ziel,
Transportprotokoll, Port, IPv4/IPv6, Zweck und Beleg festhalten. Bestehende
Verbindungen und Rückverkehr berücksichtigen; ICMPv6 nicht pauschal sperren.
Antwortverkehr ersetzt keine ausdrückliche Erlaubnis für neue Gegenverbindungen.

Der bestehende Tunnel für `dfderp.jaylab.org` ist ein Zugangsweg zur Anwendung,
auch ohne eingehende Portfreigabe am Router. Seine DNS-, TLS- und Anmelderegeln
sowie direkter Zugriff auf das Ziel sind gesondert zu prüfen. Der feste
Dual-Stack-Anschluß mit `2a02:908:c250:9d00::/59` verlangt auch Regeln für globale
IPv6-Adressen; NAT oder ULA ersetzen keine Filterprüfung. Belege und technische
Referenzen stehen unter [Internet, Domain und Tunnel](INTERNET-DOMAIN-TUNNEL.md).

## Icinga-Monitor: Platzierung noch nicht aktiviert

Ziel ist eine eigene, physisch getrennte Monitorzone ohne VLANs. Der Raspberry
Pi soll weder im Gäste- noch im IoT- oder Verwaltungsnetz als vertrauenswürdiger
Mehrzonen-Host arbeiten. Für den Iststand und die Gründe siehe
[Raspberry Pi pi-monitor](RASPBERRY-PI-MONITOR.md). Die sechs physischen Ports
sind den Bridges zugeordnet, aber Switch-Gegenports, Kabelwege und Zonen noch
nicht vollständig belegt; ein freier Port ist nicht belegt.
Bis ein tatsächlich getrennter Pfad nachgewiesen ist, keine breite
Icinga-Freigabe anlegen und keine gemeinsame Bridge oder VLAN-Lösung unterstellen.

Die Tabelle beschreibt einen Entwurf, keine wirksamen Regeln. Agent-API,
aktive Prüfungen, DNS, Zeit und Benachrichtigungen sind für die gewählte
Icinga-Betriebsart je Quelle und Ziel zu konkretisieren.

## Nachweis physischer Isolation

- Je Zone NIC, Bridge, LXC-Schnittstelle, Switchport und WLAN-Anschluß kennen.
- Zwei Zonen dürfen nicht durch eine gemeinsame ungetrennte Layer-2-Verbindung
  zusammenfallen. Verschiedene IP-Netze oder DHCP-Tags beweisen diese Trennung nicht.
- Verkehr innerhalb derselben Broadcast-Domäne kann am Router vorbeigehen.
  Solche Pfade können dessen Forward-Regeln nicht als Nachweis der Isolation nutzen.
- Mesh, Kabel-Fritzbox, statische Routen, Mehrfachanschlüsse von Clients und IPv6
  als mögliche Nebenpfade erfassen. Gast-SSID nicht ungeprüft dem Gastsegment gleichsetzen.

## Prüfnachweis

Je Test tatsächliche Quelle mit Zone/Adresse, Ziel, Protokoll/Port, erwartetes und
gemessenes Ergebnis sowie Datum erfassen. Vom Verwaltungsrechner allein läßt
sich die Sperre für Gäste nicht beweisen. Positive und negative Tests für IPv4
und IPv6 durchführen; fehlendes IPv6 nicht als bestandenen IPv6-Filtertest werten.
Bei Zustandsregeln neue Verbindungen verwenden, ohne pauschal Conntrack zu löschen.
