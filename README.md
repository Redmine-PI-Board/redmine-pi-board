# Redmine PI Board

SAFe program board for Redmine 7 (PI Planning and Iteration Planning).

## Install

    cd /path/to/redmine/plugins
    git clone <repository URL> redmine_pi_board   # folder name must be redmine_pi_board
    cd ..
    bundle exec rake redmine:plugins:migrate RAILS_ENV=production

Restart Redmine, then enable the "Program board" module in a project and
grant the permissions under Administration → Roles and permissions.

## Uninstall

    bundle exec rake redmine:plugins:migrate NAME=redmine_pi_board VERSION=0 RAILS_ENV=production
    rm -rf plugins/redmine_pi_board

Restart Redmine.


## Program Board anzeigen (PB-201)

Das Plugin stellt pro Projekt ein visuelles Program Board für ein Program Increment (PI) bereit.
Es ist als Projektmodul **Program Board** aktivierbar und erscheint als Eintrag im Projektmenü.

### Funktionen

- **PI-Auswahl:** Eine Auswahlliste zeigt alle PIs des Projekts. Vorausgewählt ist das PI, das das heutige
  Datum enthält. Gibt es keines, wird das nächste zukünftige PI gewählt. Gibt es nur vergangene PIs oder
  gar keine, zeigt das Board einen Leerzustand. Beim Wechsel werden Iterationen, Teams und Karten neu geladen.
- **Iterationen als Spalten:** Die Spalten ergeben sich aus den Iterationen des gewählten PI, sortiert nach
  Position und Startdatum. Jede Überschrift zeigt Name und Datumsbereich. Hinter den Iterationen folgt die
  Spalte **Unplanned**.
- **Teams als Zeilen:** Jedes Team ist eine Zeile (Redmine-Gruppe, verwaltet über die Team-Zuordnung des
  Projekts). Zusätzlich gibt es die Zeile **Ohne Team** für Issues ohne Teamzuordnung.
- **Echte Issues als Karten:** Die Zellen enthalten Redmine-Issues, die bei jedem Seitenaufruf aus der
  Datenbank gelesen werden. Offene Issues ohne Platzierung erscheinen in "Ohne Team / Unplanned".
  Geschlossene Issues erscheinen nur, wenn sie im PI platziert sind.
- **Auslastung:** Jede Iterationszelle zeigt die Summe der geschätzten Stunden der Karten, bei hinterlegter
  Kapazität als "Stunden / Kapazität". Issues ohne Schätzung werden separat ausgewiesen, bei Überlast wird
  die Zelle hervorgehoben.
- **Kompaktes Layout:** Die Zellen haben eine feste Höhe und scrollen intern, das Grid wird durch lange
  Kartenlisten nicht verzerrt. Die Spaltenzahl richtet sich nach den tatsächlichen Iterationen.
- **Berechtigungen:** Das Board zeigt nur Issues, die der aktuelle Benutzer sehen darf, private Issues
  eingeschlossen. Die Filterung erfolgt serverseitig über `Issue.visible`.

### Berechtigungen

| Berechtigung | Wirkung |
|---|---|
| `view_program_board` | Board ansehen |
| `edit_program_board` | Karten sind verschiebbar (Drag-and-drop) |
| `manage_capacity` | vorgesehen für die Kapazitätspflege |

### Datenmodell

Eigene Tabellen mit Präfix `pi_board_`: `program_increments`, `iterations`, `teams`, `capacities`, `placements`.

### Installation

```bash
bundle exec rake redmine:plugins:migrate NAME=redmine_pi_board RAILS_ENV=production
```

Demo-Daten für die Entwicklung:

```bash
bundle exec rake redmine:plugins:pi_board:seed_demo PROJECT=<identifier> RAILS_ENV=development
```

### Tests

```bash
RAILS_ENV=test bundle exec rails test plugins/redmine_pi_board/test
```