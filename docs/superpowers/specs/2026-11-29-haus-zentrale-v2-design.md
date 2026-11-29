# Entwurf: Überarbeitung „Jaylab Haus-Zentrale“ (Fairphone-4-Ansicht und durchgängige Etagen-/Gerätenamen)

- **Datum:** 29. November 2026
- **Status:** Entwurf zur Freigabe durch den Betreiber
- **Bezug:**
  - [Erstentwurf „Jaylab Haus-Zentrale“ (24. November 2026)](2026-11-24-haus-zentrale-dashboard-design.md)
  - [Änderungsprotokoll „Jaylab Haus-Zentrale“ (24./25. November 2026)](../../AENDERUNG-HAUS-ZENTRALE-2026-11-24.md)
  - [Zigbee2MQTT: Zugang und Empfangsprüfung](../../ZIGBEE2MQTT-ZUGANG-UND-EMPFANG.md)
  - [Betrieb, Bestandsaufnahme und Wiederherstellung](../../BETRIEB.md)

---

## 1. Absicht und Ausgangslage

Nach dem produktiven Start von **„Jaylab Haus-Zentrale“** (`uid: jaylab-haus-zentrale`, aktuell `v5` auf CT 102) und den ersten Nachbesserungen an den Row-1-Panels haben sich zwei strukturelle Schwachpunkte gezeigt:

1. **Unzureichende Darstellung auf dem Fairphone 4 (~393 px CSS-Viewport im Hochformat):**
   - Grafana ordnet im schmalen Hochformat alle Panels der Desktop-Ansicht nach `(y, x)` einspaltig untereinander an. Dadurch zerfallen räumliche Gruppen (z. B. rutscht `Creality (3D-Drucker)` bei `y=1, x=10` direkt zwischen `Waschmaschine — Daten` und `Waschmaschine — 6h Leistung`).
   - `Fenster & Türen` (horizontale/vertikale Stat-Kacheln mit langen Texten wie `0 offen (von 7 erreichbar)`) und `Creality (3D-Drucker)` (5 Stat-Kacheln nebeneinander) werden auf 393 px Breite stark gestaucht oder abgeschnitten.
   - Die 8-spaltige `Raum-Matrix (11 Klimaräume)` erzwingt auf dem Smartphone horizontales Scrollen.
   - 17-Serien-Tabellenlegenden (`Temperatur-Verlauf`) verdrängen bei geringer Panelhöhe den eigentlichen Graphen.
2. **Uneinheitliche Raum- und Gerätenamen über die gesamte Kette:**
   - In `devices.json`, Node-RED, Zigbee2MQTT und Grafana mischen sich Namensmuster mit und ohne Etagen-Präfix sowie mit und ohne Quellen-Suffix: z. B. `Vincent (SHC)` gegenüber `Schlafzimmer Vincent`, `Samuel (SHC)` gegenüber `Schlafzimmer Samuel`, `Badezimmer (SHC)`/`Badezimmer (Aqara)` ohne `E3`, `Küche (Aqara)` ohne `E2`, `Schlafzimmer Eltern (SHC)` gegenüber `Schlafzimmer Eltern` ohne `(Aqara)`, `HT-EG-Schlafzimmer` obwohl `E1`, `Umkleidezimmer OG` gegenüber `E2 Umkleideraum`, sowie der Tippfehler `Schlafzimmmer Samuel` im Node-RED-Tab `zigbee2mqtt` und fehlende Etagen bei `Lea Arbeitszimmer` (`E3`), `Waschküche` (`E0`) und `Tiefkeller`.

Ziel dieses Entwurfs ist ein **einheitliches, etagenbasiertes Namensmodell über die gesamte Kette** (soweit ohne Bruch historischer Daten und Alt-Dashboards möglich) sowie eine **dedizierte Fairphone-4-Ansicht (`Jaylab Haus-Zentrale (Mobil)`)**, die aus demselben Generator erzeugt wird.

---

## 2. Bestandsaufnahme der gesamten Kette & Schutzregeln

Die folgende Übersicht zeigt Istzustand und geplante Angleichung je Schicht:

| Schicht | Istzustand (gemessen) | Risiko bei Änderung | Zielzustand (Entwurf) |
| --- | --- | --- | --- |
| **1. Bosch SHC** (`192.168.40.231`) | Geräte-IDs (`hdm:...`) unveränderlich; einzelne SHC-Namen ungenau (`HT-EG-Schlafzimmer` in `E1`, `Ela-Wandheizung`, Räume ohne `E3`/`E0`) | Keine automatische Schreibänderung am SHC (nur lesender API-Zugriff gemäß Betriebsregel) | SHC bleibt unangetastet; kanonische Abbildung erfolgt ab `devices.json` / Node-RED |
| **2. Zigbee2MQTT** (`CT 121`) | `friendly_name` = IEEE-Adresse (`0x00158d0009...`); `description` ohne Etagen (`Keller`, `Küche`, `Badezimmer`, `Schlafzimmer ...`) | Änderung von `friendly_name` würde MQTT-Topics und `zigbee2mqtt-in`-Bindings brechen | `friendly_name` (= IEEE) bleibt **unverändert**; `description` wird auf kanonische Namen inkl. Etage angepaßt (`E3 Badezimmer`, `E2 Küche`, `Tiefkeller` usw.) |
| **3. MQTT** (`mqtt.jaylab.local:8883`) | Topics `zigbee2mqtt/0x00158d...` | Topic-Änderung bricht Node-RED-Empfang und `deviceId`-Historie | Topics bleiben **100 % unverändert** |
| **4. Node-RED** (`CT 105`, `flows.json`) | Neue Tabs nutzen `devices.json` (`powerMeter`, `applianceState`, `roomClimate`, `deviceHealth`, `contactStatus`); Alt-Tab `zigbee2mqtt` enthält Typo `Schlafzimmmer Samuel`, `room: "Kueche"` und `aquara-SZ-*`; Alt-Tabs `Temperatur`/`Ventilstellung`/`Humidity`/`Fensterkontakt` leiten `msg.payload[i].room` vom SHC durch | Änderung von Measurement-Namen (`aquara-SZ-*`, `temperature`, `ShutterContact`) bricht die 5 Alt-Dashboards und trennt historische Zeitreihen | `deviceId` und bestehende Measurement-Namen bleiben **unverändert**; neue/aktualisierte Node-RED-Tags (`deviceName`, `room`) und Node-Namen (`Schlafzimmmer` → `E3 Schlafzimmer Samuel`) werden aus `devices.json` gepflegt |
| **5. InfluxDB Cloud** (`f7QzURA7k`) | Buckets `shcbucket` und `zigbee2mqtt`; historische Serien hängen an `deviceId` und Measurement-Namen | Umbenennen von Measurements/Buckets führt zu Datenverlust oder doppelten Serien | Buckets, Measurements und `deviceId`-Tags bleiben **unverändert**; neue Datenpunkte tragen konsistente `deviceName`- und `room`-Tags |
| **6. Grafana** (`CT 102`) | `Jaylab Haus-Zentrale` (`v5`) + 5 Alt-Dashboards (`_ts0ZCT4k`, `mttazdTnz`, `unEDfmJVk`, `kgz9x6J4z`, `YjZPR_A7k`, `wbQMs6J4k`) | Alt-Dashboards sollen als Rückfall bestehen bleiben | Alt-Dashboards bleiben **zu 100 % unverändert**; `Jaylab Haus-Zentrale` (Desktop) und `Jaylab Haus-Zentrale (Mobil)` nutzen durchgängig die neuen kanonischen Namen |

### Verbindliche Schutzregeln

1. **Unveränderliche Schlüssel:** Alle `deviceId`-Werte (`hdm:HomeMaticIP:...`, `hdm:ZigBee:...`, `zigbee2mqtt/0x...`), Zigbee2MQTT-`friendly_name`-Einträge und historischen Measurement-Namen bleiben unverändert.
2. **Einzige Quelle der Wahrheit:** `scripts/haus-zentrale/devices.json` definiert verbindlich Etage, Raumname, kanonischen Gerätenamen, Farbe und Zuordnung für Node-RED und beide Grafana-Dashboards.
3. **Alte Dashboards bleiben unberührt:** Alle fünf bestehenden Dashboards sowie das Library Panel `wbQMs6J4k` bleiben unverändert.

---

## 3. Kanonisches Etagen- und Namensmodell

### 3.1 Etagen-Systematik (vom Betreiber bestätigt)

`E0`, `E1`, `E2` und `E3` bezeichnen durchgehend die Etagen; der tiefste Kellerbereich führt die eigenständige Ortsbezeichnung `Tiefkeller`:

| Etage / Bereich | Kanonische Räume |
| --- | --- |
| **`E3`** | `E3 Badezimmer`, `E3 Ankleidezimmer`, `E3 Lea Arbeitszimmer`, `E3 Schlafzimmer Eltern`, `E3 Schlafzimmer Samuel`, `E3 Schlafzimmer Vincent` |
| **`E2`** | `E2 Wohn-/Eßzimmer`, `E2 Arbeitszimmer`, `E2 Umkleideraum`, `E2 Küche` |
| **`E0`** | `E0 Waschküche`, `E0 Keller`, `E0 Wagenhalle`, `E0 Haus-Foyer` |
| **`Tiefkeller`** | `Tiefkeller` |
| **Haus / Außen** | `Haus` (Alarm, Anwesenheitssimulation), `Außenbereich` (Kamera `3yes`) |

### 3.2 Klimasensoren (17 Fühler: 10 SHC-TRVs, 1 SHC-THB, 6 Aqara)

Einheitliches Muster: **`<Etage/Ort> <Raum> (<Quelle>)`** (und bei mehreren Fühlern in `E2 Wohn-/Eßzimmer` nach Funktionsort unterschieden). Alle bestehenden Hex-Farben bleiben identisch erhalten:

| `deviceId` | Bisheriger Anzeigename | Neuer kanonischer Name | Kanonischer Raum | Farbe |
| --- | --- | --- | --- | --- |
| `hdm:HomeMaticIP:3014F711A000005D58597571` | `Badezimmer (SHC)` | **`E3 Badezimmer (SHC)`** | `E3 Badezimmer` | `#F2495C` |
| `zigbee2mqtt/0x00158d00091adbe3` | `Badezimmer (Aqara)` | **`E3 Badezimmer (Aqara)`** | `E3 Badezimmer` | `#C0D8FF` |
| `hdm:HomeMaticIP:3014F711A0000053985846BB` | `Ankleidezimmer` | **`E3 Ankleidezimmer (SHC)`** | `E3 Ankleidezimmer` | `#8AB8FF` |
| `hdm:HomeMaticIP:3014F711A0000053985B4092` | `Lea Arbeitszimmer` | **`E3 Lea Arbeitszimmer (SHC)`** | `E3 Lea Arbeitszimmer` | `#1F78C1` |
| `hdm:HomeMaticIP:3014F711A000005398584BCF` | `Samuel (SHC)` | **`E3 Schlafzimmer Samuel (SHC)`** | `E3 Schlafzimmer Samuel` | `#E07A5F` |
| `zigbee2mqtt/0x00158d00091a463f` | `Schlafzimmer Samuel` | **`E3 Schlafzimmer Samuel (Aqara)`** | `E3 Schlafzimmer Samuel` | `#EAB839` |
| `hdm:HomeMaticIP:3014F711A000005398584A0F` | `Vincent (SHC)` | **`E3 Schlafzimmer Vincent (SHC)`** | `E3 Schlafzimmer Vincent` | `#FF9830` |
| `zigbee2mqtt/0x00158d00091a459e` | `Schlafzimmer Vincent` | **`E3 Schlafzimmer Vincent (Aqara)`** | `E3 Schlafzimmer Vincent` | `#37872D` |
| `hdm:HomeMaticIP:3014F711A000289BB85F32B0` | `Raumthermostat` | **`E2 Raumthermostat (SHC)`** | `E2 Wohn-/Eßzimmer` | `#3274D9` |
| `hdm:HomeMaticIP:3014F711A000005BB85F9E0D` | `Wohnzimmer` | **`E2 Wohnzimmer (SHC)`** | `E2 Wohn-/Eßzimmer` | `#5794F2` |
| `hdm:HomeMaticIP:3014F711A000005BB85F9F08` | `Esseck` | **`E2 Esseck (SHC)`** | `E2 Wohn-/Eßzimmer` | `#B877D9` |
| `hdm:HomeMaticIP:3014F711A000005D585C78C6` | `Arbeitszimmer` | **`E2 Arbeitszimmer (SHC)`** | `E2 Arbeitszimmer` | `#73BF69` |
| `hdm:HomeMaticIP:3014F711A000005D585C79B6` | `Umkleidezimmer OG` | **`E2 Umkleideraum (SHC)`** | `E2 Umkleideraum` | `#FADE2A` |
| `zigbee2mqtt/0x00158d00091c96be` | `Küche (Aqara)` | **`E2 Küche (Aqara)`** | `E2 Küche` | `#9FDD12` |
| `hdm:HomeMaticIP:3014F711A000005D5859748B` | `Schlafzimmer Eltern (SHC)` | **`E3 Schlafzimmer Eltern (SHC)`** | `E3 Schlafzimmer Eltern` | `#A352CC` |
| `zigbee2mqtt/0x00158d00091adb08` | `Schlafzimmer Eltern` | **`E3 Schlafzimmer Eltern (Aqara)`** | `E3 Schlafzimmer Eltern` | `#CA95E5` |
| `zigbee2mqtt/0x00158d00091a4176` | `Tiefkeller` | **`Tiefkeller (Aqara)`** | `Tiefkeller` | `#0BD7CD` |

### 3.3 Tür- und Fensterkontakte (`SWD`, 9 Kontakte)

Einheitliches Muster: **`<Etage/Ort> <Raum/Öffnung>`**:

| `deviceId` | Bisheriger Name | Neuer kanonischer Name | Kanonischer Raum |
| --- | --- | --- | --- |
| `hdm:HomeMaticIP:3014F711A000009D585A25E5` | `Fenster Bad` | **`E3 Badezimmer Fenster`** | `E3 Badezimmer` |
| `hdm:HomeMaticIP:3014F711A000009398584465` | `Fenster Samuel` | **`E3 Schlafzimmer Samuel Fenster`** | `E3 Schlafzimmer Samuel` |
| `hdm:HomeMaticIP:3014F711A000009A185930F2` | `Fenster Vincent` | **`E3 Schlafzimmer Vincent Fenster`** | `E3 Schlafzimmer Vincent` |
| `hdm:HomeMaticIP:3014F711A000009D5858CD31` | `Fenster Esszimmer` | **`E2 Wohn-/Eßzimmer Fenster`** | `E2 Wohn-/Eßzimmer` |
| `hdm:HomeMaticIP:3014F711A000009D585A160F` | `Fenster Arbeitszimmer` | **`E2 Arbeitszimmer Fenster`** | `E2 Arbeitszimmer` |
| `hdm:HomeMaticIP:3014F711A000009D585A191E` | `Fenster EG Schlafzimmer` | **`E3 Schlafzimmer Eltern Fenster`** | `E3 Schlafzimmer Eltern` |
| `hdm:HomeMaticIP:3014F711A000009D585A1636` | `Garagentor` | **`E0 Wagenhalle Garagentor`** | `E0 Wagenhalle` *(Außenkontakt)* |
| `hdm:HomeMaticIP:3014F711A000009D585A1652` | `Tür Hauseingang` | **`E0 Haus-Foyer Haustür`** | `E0 Haus-Foyer` *(Außenkontakt)* |
| `hdm:HomeMaticIP:3014F711A000009398584454` | `Werkstattfenster` | **`Tiefkeller Werkstattfenster`** | `Tiefkeller` |

### 3.4 Smart-Steckdosen, Systemgeräte und Raum-Reihenfolge

- **Smart-Steckdosen (`4` Geräte):** Die kanonischen Gerätenamen bleiben prägnant (`Waschmaschine`, `Creality`, `ZS Kompressor`, `Springer`), erhalten aber durchgängig den kanonischen Raum mit Etage:
  - `Waschmaschine` → **`E0 Waschküche`**
  - `Creality` → **`E0 Keller`**
  - `ZS Kompressor` → **`E0 Keller`**
  - `Springer` → **`E3 Schlafzimmer Eltern`**
- **System- und Sicherheitsgeräte:** `Alarmsystem` (`Haus`), `Anwesenheitssimulation` (`Haus`), `Außenkamera 3yes` (`Außenbereich`).
- **Sortierreihenfolge der 11 Klimaräume (`matrixRooms`, von oben nach unten):**
  1. `E3 Badezimmer`
  2. `E3 Ankleidezimmer`
  3. `E3 Lea Arbeitszimmer`
  4. `E3 Schlafzimmer Eltern`
  5. `E3 Schlafzimmer Samuel`
  6. `E3 Schlafzimmer Vincent`
  7. `E2 Wohn-/Eßzimmer`
  8. `E2 Arbeitszimmer`
  9. `E2 Umkleideraum`
  10. `E2 Küche`
  11. `Tiefkeller`

---

## 4. Zwei-Ansichten-Architektur (Desktop + Fairphone 4 Mobil)

### 4.1 Grundprinzip

Ein gemeinsamer Generator (`scripts/haus-zentrale/build_grafana_dashboard.ps1` auf Basis von `devices.json`) erzeugt zwei synchron gehaltene Dashboards auf CT 102:

1. **`Jaylab Haus-Zentrale`** (`uid: jaylab-haus-zentrale`): Bestehende Desktop-Ansicht mit dem bereinigten Namensmodell und einem Dashboard-Link **`Mobilansicht (Fairphone)`** in der Kopfleiste (`links[]`).
2. **`Jaylab Haus-Zentrale (Mobil)`** (`uid: jaylab-haus-zentrale-mobil`): Eigens für das **Fairphone 4 (~393 px CSS-Breite im Hochformat)** entworfene Ansicht mit Dashboard-Link **`Desktop-Ansicht`** in der Kopfleiste.

### 4.2 Layout und Panel-Aufbau für „Jaylab Haus-Zentrale (Mobil)“

Alle Panels verwenden durchgängig **`w = 24`** (einspaltig) in streng absteigender `y`-Reihenfolge ohne nebeneinanderliegende Desktop-Blöcke, damit die mobile Stapelung exakt der gewünschten Lesefolge entspricht:

#### Row 1: `Auf einen Blick` *(offen)*

1. **`Waschmaschine — Status`** (`stat`, `w=24, h=3`): Vollbreite Hero-Ampel (`Aus` / `Bereit` / `Läuft` / `Fertig`, `colorMode: background_solid`, `valueSize: 32`).
2. **`Waschmaschine — Daten`** (`table`, `w=24, h=4`, `showHeader: false`, `cellHeight: md`): Kompakte 2-Spalten-Tabelle (`Kennzahl | Wert` für `Leistung`, `Zyklus`, `Dauer`, `Letztes Ende`) statt enger Stat-Zeilen.
3. **`Waschmaschine — 6h Leistung`** (`timeseries`, `w=24, h=5`): 6h-Kurve mit Schwellen (`4 W` / `10 W`) und kompakter Listen-Legende (`displayMode: list`, `placement: bottom`).
4. **`Fenster & Türen`** (`table`, `w=24, h=4`, `showHeader: false`, `cellHeight: md`): Kompakte 2-Spalten-Tabelle (`Status`, `Offen`, `Nicht erreichbar`) mit automatischem Textumbruch (`custom.wrapText: true`) bzw. kompakter Darstellung, so daß lange Kontaktnamen auf 393 px Breite nicht abgeschnitten werden.
5. **`Alarmsystem & Anwesenheit`** (`table`, `w=24, h=4`, `showHeader: false`, `cellHeight: md`): 2-Spalten-Statusliste mit farbcodiertem `Status`-Badge (`color-background`).
6. **`Auffällige Geräte`** (`table`, `w=24, h=4`, `showHeader: false`, `cellHeight: md`): 2-Spalten-Statusliste (`Gesamt`, `Bosch SHC`, `Aqara`) mit farbcodierter `Anzahl`.
7. **`Weitere Verbraucher`** (`table`, `w=24, h=4`, `showHeader: false`, `cellHeight: md`): Gemeinsame 2-Spalten-Statusliste (`Gerät | Zustand`) für `Creality` (`Aus`/`Bereit`/`Druckt`/`Fertig` + Watt), `ZS Kompressor` und `Springer` (`Ein (X W)` / `Aus` / `Nicht erreichbar`) — ersetzt auf dem Handy die gedrängte 5-Kachel-Leiste von `Creality`.

#### Row 2: `Räume & Klima` *(offen)*

- **`Raum-Übersicht (11 Klimaräume)`** (`table`, `w=24, h=11`): Schlanke **4-Spalten-Tabelle ohne horizontales Scrollen**, passend für ~393 px Viewport:
  - `Raum` (linksbündig, z. B. `E3 Schlafz. Vincent` / voller Name mit sauberem `width`-Budget)
  - `Ist °C` (farbcodiert, 24h-Frischeregel für Aqara)
  - `Soll °C`
  - `Fenster` (kompakte Status-Zelle `Zu` / `Offen` / `N. err.` / `–`)

#### Row 3: `Heizungsdetails & Verläufe` *(eingeklappt)*

- **`Heizungsdetails (11 Räume)`** (`table`, `w=24, h=11`): Ergänzungstabelle für die Sekundärspalten (`Raum | Diff °C | Ventil % | Feuchte % | Bedarf`), die auf dem Smartphone nicht in Row 2 gequetscht werden.
- **`Temperatur-Verlauf`**, **`Ventilstellung`**, **`Luftfeuchtigkeit`** (`timeseries`, jeweils `w=24, h=8`): Alle Zeitreihen nutzen im Mobil-Dashboard `displayMode: list` statt `displayMode: table` für die Legende, damit die Kurvenfläche auf dem Handy groß genug bleibt.

#### Row 4: `Energie & Verbraucher` *(eingeklappt)*

- `Leistungsverlauf (W)` (`w=24, h=7`, Listen-Legende)
- `Energieverbrauch je Zeitraum (kWh)` (`w=24, h=7`, Listen-Legende)
- `Verbraucher-Übersicht` (`table`, `w=24, h=5`, kompakte Spalten `Verbraucher | Zustand | Leistung | Zyklus`)

#### Row 5: `Türen, Fenster & Wetter` *(eingeklappt)*

- `Tür- und Fenster-Verlauf` (`state-timeline`, `w=24, h=8`)
- `Luftdruck` (`table`, `w=24, h=3`, 2-Spalten-Tabelle für aktuellen Wert & 3h-Tendenz)
- `Luftdruck 7-Tage-Verlauf` (`timeseries`, `w=24, h=7`, Listen-Legende)

#### Row 6: `Sensoren & Technik` *(eingeklappt)*

- `SHC-Gerätegesundheit` (`table`, `w=24, h=10`)
- `Aqara-Diagnose` (`table`, `w=24, h=7`)
- `Aqara Batteriespannung`, `Aqara Batterie in %`, `Aqara Funkqualität (LQI)` (`timeseries`, jeweils `w=24, h=7`, Listen-Legende)

### 4.3 Sichtprüfung mit Android Studio / Mirroring

Nach der späteren Umsetzung erfolgt eine reale Abnahme direkt am **Fairphone 4** (über Android Studio Device Mirroring oder direkt im mobilen Browser):

1. Öffnen von `https://grafana.jaylab.org/grafana/d/jaylab-haus-zentrale-mobil/jaylab-haus-zentrale-mobil` im Hochformat.
2. Prüfen, daß in **Row 1** und **Row 2** **kein horizontales Scrollen** nötig ist und keine Texte oder Zahlen abgeschnitten werden.
3. Prüfen, daß `Waschmaschine — Status`, `Fenster & Türen`, `Alarmsystem & Anwesenheit`, `Auffällige Geräte` und `Weitere Verbraucher` sauber lesbar sind.
4. Aufklappen von **Row 3–6** und Sichtprüfung einer Zeitreihe sowie des Umschalt-Links `Desktop-Ansicht` ↔ `Mobilansicht (Fairphone)`.

---

## 5. Geplanter Umsetzungs- und Rücknahmeablauf (Übersicht)

Nach Freigabe dieses Entwurfs wird ein detaillierter Umsetzungsplan in vier aufeinander aufbauenden Paketen erstellt:

1. **Paket 1 — Kanonischer Katalog (`devices.json` + Unit-Tests):** Etagen- und Gerätenamen gemäß Abschnitt 3 festlegen, Farb- und Raumzuordnung prüfen.
2. **Paket 2 — Node-RED (`CT 105`):** Vorab-PBS-Snapshot + `flows.json`-Sicherung unter `/root/.local/jaylab/...`; Aktualisierung der `deviceName`- und `room`-Tags in den Tabs `Steckdosen & Geräte`, `Raumklima (Soll)`, `Sicherheit & Gesundheit` sowie Bereinigung von Typo/Tags im Tab `zigbee2mqtt` (unter strenger Beibehaltung der `payload: ""`-Regel und aller bestehenden Measurements).
3. **Paket 3 — Zigbee2MQTT (`CT 121`):** Vorab-Sicherung von `configuration.yaml`; Pflege der `description`-Felder auf die kanonischen Namen (`friendly_name` = IEEE-Adresse bleibt unangetastet).
4. **Paket 4 — Grafana (`CT 102`):** Erweiterung von `build_grafana_dashboard.ps1` um das Mobil-Dashboard `jaylab-haus-zentrale-mobil`, Deployment beider Dashboards über die Grafana-HTTP-API, dreifache Live-Abnahme und anschließende Sichtprüfung auf dem Fairphone 4.

Für alle drei Zielcontainer (`CT 105`, `CT 121`, `CT 102`) greifen die dokumentierten Sicherungs- und Rücknahmeverfahren gemäß [BETRIEB.md](../../BETRIEB.md).
