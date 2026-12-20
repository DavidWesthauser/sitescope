# sitescope

Zeichnungen, die dort bleiben, wo die Arbeit ist. Man scannt einen Raum einmal mit der iPhone-Kamera und zeichnet dann Linien und Formen auf Wände und Flächen oder heftet Fotos daran; was zu tun ist, steht in der Beschreibung des Raums. Öffnet später ein Kollege denselben Raum und das iPhone erkennt ihn wieder, erscheint jede Zeichnung an ihrem Platz. Außerhalb des Raums öffnet sich derselbe Raum als 3D-Modell.

Native iOS-App ab iOS 17 (SwiftUI, ARKit, RealityKit) mit Supabase als Backend. Auf iPhones mit LiDAR nutzt der Scan den Sensor; ohne LiDAR funktioniert alles mit der Kamera. Es gibt keine iOS-Abhängigkeiten von Drittanbietern. Projekt im Kurs TIF24A der DHBW von Leonard Aichele und David Westhauser. Repository: <https://github.com/DavidWesthauser/sitescope>.

Inhalt: [Abgabe](#abgabe) · [Anforderungen und Umsetzungsstand](#anforderungen-und-umsetzungsstand) · [Installation und Ausführung](#installation-und-ausführung) · [Cloud-Backend](#cloud-backend) · [Automatisierte Tests](#automatisierte-tests) · [Bedienung](#bedienung) · [KI-Nutzung](#ki-nutzung) · [Dokumentation](#dokumentation)

## Abgabe

- **Bewerteter Stand:** der Branch `main`. Er ist in das Remote-Repository gepusht und im Git-Bundle enthalten (`git bundle create sitescope.bundle --all`, mit vollständiger Historie).
- **App:** native iOS-App über TestFlight. Xcode Cloud baut `main` mit dem Workflow „TestFlight“. Der vollständige Commit-Hash sowie Version und Build-Nummer des TestFlight-Builds stehen in der Moodle-Abgabe.
- **Backend:** das gehostete Supabase-Projekt läuft mit Testdaten bis zum Abschluss der Bewertung. Eine eigene Instanz lässt sich aus dem Repository aufsetzen (siehe [Cloud-Backend](#cloud-backend)).
- **Zugangsdaten:** Testkonten für das gehostete Backend und die Konfiguration (Supabase-URL, Publishable Key) stehen in der Moodle-Abgabe, nicht im Repository.
- **Secrets:** Im Repository und in der App steht kein geheimer Schlüssel, nur der öffentliche Publishable Key wird beim Build eingesetzt. `sitescope/Resources/Secrets.example.xcconfig` beschreibt die nötigen Variablen; `Secrets.xcconfig` ist per `.gitignore` ausgeschlossen. Build-Artefakte und temporäre Dateien sind ebenfalls ausgeschlossen.

## Anforderungen und Umsetzungsstand

Stand: 20. Dezember 2026. Details: [docs/STATUS.md](docs/STATUS.md). Wortlaut der Anforderungen: [docs/REQUIREMENTS.md](docs/REQUIREMENTS.md).

✅ umgesetzt · 🟡 teilweise umgesetzt · ❌ nicht umgesetzt

### Vereinbarte projektspezifische MUST-HAVEs

Wortlaut aus unserem eingereichten Anforderungsdokument „Anforderungen Projekt Entwicklung mobiler Apps“.

| ID | Anforderung | Stand | Was es gibt, was fehlt |
|---|---|---|---|
| M1 | Erstellen, Bearbeiten, Speichern sowie Löschen (lokal und auf einem Server) von digitalen Raumnotizen | ✅ | Zeichnungen, Beschreibung, Maße und Status werden auf dem iPhone angelegt, geändert und gelöscht und auf den Server hochgeladen. |
| M2 | Nachträgliches Hochladen von Dateien, nachdem ein User eine Datei erstellt hat, während sein Gerät keinen Internetzugang hatte | ✅ | Änderungen warten in einer Warteschlange auf dem iPhone und gehen hoch, sobald es online ist, beim Zurückkehren in die App oder beim Aktualisieren; Konflikte werden pro Feld zusammengeführt. Automatisch mit einem Fake-Server getestet |
| M3 | Aufrufen von digitalen Raumnotizen als AR-Ansicht (vor Ort) sowie als 3D-Ansicht | ✅ | Geführter Scan, Zeichnen in AR, AR-Rundgang, 3D-Ansicht ohne Kamera. Auf zwei iPhones getestet: einem iPhone Pro mit LiDAR und einem iPhone ohne LiDAR. Hat sich ein Raum stark verändert, wird er als neuer Raum gescannt; ein bestehender Scan wird nicht ersetzt |
| M4 | Verwaltung von Accounts und deren Dateien auf einem Backend-Server | ✅ | Accounts, Datensätze, Scans und Bilder liegen im gehosteten Supabase-Projekt. |
| M5 | Rollenverwaltung mit unterschiedlichen Rechten (Lesen, Schreiben, Löschen) bzgl. eines Projekts (z. B. Löschen eines Raums) | ✅ | Admin, verantwortlich, Mitglied und extern, vergeben pro Projekt, Haus oder Raum und durch Row-Level-Security auf dem Server durchgesetzt. Einen Raum löschen darf nur, wer für ihn verantwortlich ist. Im Simulator geprüft und mit automatischen Datenbanktests (`supabase/tests/`) abgesichert |
| M6 | Einloggen auf einem Smartphone per Username und Passwort | ✅ | Anmeldung mit E-Mail-Adresse als Benutzername und Passwort; Registrieren, Abmelden und Passwort zurücksetzen |
| M7 | Darkmode | ✅ | Systemfarben und eigene Farben für hell, dunkel und hohen Kontrast; Einstellung **Darstellung** mit System, Hell oder Dunkel. Die AR-Ansicht nutzt für Zeichnungen und Hinweise feste Farben, damit sie auf dem Kamerabild lesbar bleiben |
| M8 | Kommentarfunktion zu Projekten, Häusern, Räumen (Bilder, Audio, Text) | ✅ | Kommentare mit Text, Foto und Sprachnachricht, Antworten, Löschen, Ausblenden durch Admins. Nur online; Sprachnachrichten mit dem gehosteten Backend getestet |
| M9 | Navigierbare Ordnerstruktur (Projekt – Häuser – Räume) | ✅ | Alle drei Ebenen, mit dem Server synchronisiert. |

### Allgemeine MUST-HAVEs des Kurses

| ID | Anforderung | Stand | Was es gibt, was fehlt |
|---|---|---|---|
| G1 | Mobile-First-Design, UI/UX | ✅ | Native SwiftUI-Listen, -Formulare und -Sheets nach Apples Human Interface Guidelines. Keine Prüfung mit VoiceOver |
| G2 | Datenhaltung in der Cloud | ✅ | Datensätze in Postgres; Scans, Bilder und Sprachnachrichten in Supabase Storage |
| G3 | Accounts und serverseitiger Zugriffsschutz | ✅ | Row-Level-Security, Spaltenrechte und Storage-Policies auf dem Server. Automatisch getestet (`supabase/tests/`) und von Hand gegen die API geprüft |
| G4 | Native Gerätefunktion | ✅ | Kamera mit ARKit im Hauptablauf, Fotoauswahl, Mikrofon für Sprachnachrichten; Berechtigungen werden erfragt, eine Ablehnung wird erklärt. Auf zwei iPhones getestet |
| G5 | Fehlerbehandlung und Zustand | ✅ | Prüfung der Eingaben, verständliche Serverfehler, Offline-Status in der unteren Leiste, fehlgeschlagene Änderungen mit erneutem Versuch, Synchronisieren beim Zurückkehren, Umgang mit AR-Unterbrechungen. Wird die App zwangsweise beendet, gehen ungesicherte AR-Entwürfe verloren |
| G6 | Automatisierte Tests | ✅ | Unit-, Integrations- und Datenbanktests; 6 UI-Abläufe mit 3 Fehlerfällen. Laufen ohne Konto und ohne Server |
| G7 | Codequalität und Architektur | ✅ | MVVM: Views → `@Observable`-ViewModels → Services hinter Protokollen → reine Logik in `Core/`. Mit `swift-format` formatiert und gelintet |
| — | Reproduzierbares Backend mit Seed-Daten | ✅ | Schema und alle Änderungen als Migrationen in `supabase/migrations/`, Testdaten mit einem Konto pro Rechtestufe in `supabase/seed.sql`; lokal mit `supabase db reset` geprüft. Testkonten für das gehostete Backend stehen in der Moodle-Abgabe |

### NICE-TO-HAVEs

Nur umgesetzte NICE-TO-HAVEs. N1 bis N3 stammen aus unserem Anforderungsdokument, die übrigen sind dazugekommen.

| ID | Funktion | Stand | Was gebaut ist und wo es in der App liegt |
|---|---|---|---|
| N1 | Spracheinstellung | ✅ | Englisch und Deutsch, auch die Texte der Berechtigungsabfragen. **Einstellungen → Sprache** stellt die App sofort um, unabhängig von der Sprache des iPhones |
| N2 | LiDAR-Unterstützung beim Scannen | ✅ | Auf iPhones mit LiDAR nutzt ARKit den Sensor beim Scannen, um Wände, Boden und Decke genauer zu erkennen; daraus entsteht das 3D-Modell in **In 3D ansehen**. iPhones ohne LiDAR scannen nur mit der Kamera. Gespeichert werden die erkannten Flächen, nicht das rohe LiDAR-Mesh |
| N3 | Export als 3D-Datei | ✅ | In einem Raum **In 3D ansehen → Exportieren**: USDZ mit den angehefteten Fotos als Textur oder OBJ (nur das Modell), über das Teilen-Menü |
| N5 | Fotos im Raum anheften | ✅ | In **In AR zeichnen** mit dem Werkzeug **Foto** ein Bild auf eine Wand oder Fläche setzen. Es steht aufrecht und lässt sich in Vierteldrehungen drehen und verschieben |
| N6 | Formen und Farben | ✅ | In **In AR zeichnen** neben freien Linien Rechteck, Kreis und Dreieck, waagerecht ausgerichtet; acht Farben. Mit **Auswählen** lassen sich Farbe und Größe nachträglich ändern |
| N7 | Zeichnen auf angehaltenem Bild | ✅ | **Anhalten** in der AR-Werkzeugleiste hält das Kamerabild fest; man zeichnet in Ruhe darauf, die Zeichnung landet trotzdem an der richtigen Stelle im Raum. **Live** schaltet zurück |
| N8 | Geführter Scan und geführtes Wiedererkennen | ✅ | Der Scan-Coach führt Schritt für Schritt durch den Scan (Boden oder Decke, Wände, Standorte) und zeigt eine Live-Miniatur des Raums. Beim Wiedererkennen führen ein Pfeil und Hinweise durch den Raum |
| N9 | Ansichtsfoto zum Wiedererkennen | ✅ | Beim Scannen unter **Scan-Optionen → Ansichtsfoto sichern**. Wird der Raum wieder geöffnet, zeigt das Foto, nach welcher Ansicht man suchen soll |
| N10 | Bilder für Projekte, Häuser und Räume | ✅ | Im Bearbeiten-Modus eines Projekts, Hauses oder Raums ein Foto auswählen oder aufnehmen; es erscheint oben auf dem Screen und in der Liste |
| N11 | Passwort zurücksetzen | ✅ | **Passwort vergessen?** auf dem Anmeldebildschirm schickt eine E-Mail; der Link öffnet die App direkt zum Festlegen eines neuen Passworts |

**Nicht umgesetzt aus der ursprünglichen Liste:**

- N3, Teil Video: Export eines Videos vom AR-Rundgang
- N4: Zwei-Faktor-Authentifizierung

## Installation und Ausführung

**Unterstützte Plattform:** iPhone ab iOS 17 (ARKit World Tracking). LiDAR ist optional und wird, wenn vorhanden, beim Scannen genutzt. iPad und Mac werden nicht unterstützt. Im Simulator läuft alles außer Kamera, AR und Scannen.

**Getestet auf:**

- iPhone-17-Simulator, iOS 27.2 (Xcode 27.2): alle Screens und die automatischen Tests (10. Dezember 2026)
- iPhone-18-Pro-Simulator: Anmelden, Projekte, Teilen und Synchronisieren gegen das gehostete Backend (27. und 28. November 2026)
- Zwei echte iPhones, vom Team durchgetestet (Dezember 2026): ein iPhone Pro mit LiDAR und ein iPhone ohne LiDAR, beide mit dem TestFlight-Build

**Voraussetzungen:** ein Mac mit Xcode und Swift 6 (getestet mit Xcode 27.2), eine Apple-ID in Xcode und ein Supabase-Projekt (siehe [Cloud-Backend](#cloud-backend)). Auf dem iPhone muss der Entwicklermodus eingeschaltet sein.

1. Das Repository klonen und `sitescope.xcodeproj` öffnen.
2. `sitescope/Resources/Secrets.example.xcconfig` nach `sitescope/Resources/Secrets.xcconfig` kopieren und die Supabase-URL und den Publishable Key eintragen (siehe unten). Git ignoriert diese Datei.
3. Für das eigene iPhone: in Xcode unter **Settings → Accounts** anmelden und in `Secrets.xcconfig` das eigene Team und eine eigene Bundle-ID eintragen (Beispiel in `Secrets.example.xcconfig`). Die Bundle-ID im Repository gehört dem DHBW-Team. Für den Simulator ist das nicht nötig.
4. Das iPhone anschließen und dem Mac vertrauen, es als Ziel wählen und auf **Run** drücken. Ohne iPhone einen Simulator wählen.
5. Registrieren oder anmelden. Ohne `Secrets.xcconfig` zeigt die App nur den Anmeldebildschirm mit einem Hinweis.

**TestFlight:** Der Abgabe-Build kommt aus Xcode Cloud: Der Workflow „TestFlight“ baut `main`, wenn er von Hand gestartet wird. Der Workflow braucht die Umgebungsvariablen `SUPABASE_URL` und `SUPABASE_ANON_KEY` (Publishable Key); `ci_scripts/ci_post_clone.sh` macht daraus `Secrets.xcconfig`.

Das Xcode-Projekt wird erzeugt: Änderungen gehören in `scripts/generate_project.py`, danach `python3 scripts/generate_project.py` ausführen. `project.pbxproj` nicht von Hand ändern.

## Cloud-Backend

Ausführliche Anleitung: [docs/BACKEND_SETUP.md](docs/BACKEND_SETUP.md). Datenmodell, Rechte und API: [docs/DATABASE_API.md](docs/DATABASE_API.md).

Das ganze Backend steht im Repository: `supabase/migrations/` enthält das Schema (Tabellen, Row-Level-Security, Serverfunktionen, Trigger, Storage-Bucket mit Policies), `supabase/seed.sql` die Testdaten. Das Basis-Schema `20261126120000_schema.sql` wurde am 8. Dezember 2026 nur lesend vom gehosteten Projekt übernommen.

**Eigene Instanz**

1. Ein Supabase-Projekt anlegen. Unter **Authentication → Providers → Email** die Anmeldung mit E-Mail und Passwort einschalten; *Confirm email* darf zum Testen aus sein.
2. Unter **Authentication → URL Configuration** `sitescope://auth` zu den Redirect URLs hinzufügen, damit die Links zum Bestätigen und zum Zurücksetzen des Passworts die App öffnen.
3. Die [Supabase-CLI](https://supabase.com/docs/guides/local-development/cli/getting-started) installieren, `supabase login` ausführen und das **neue** Projekt verknüpfen: `supabase link --project-ref <project-ref>`.
4. Schema und Testdaten einspielen: `supabase db push --include-seed`. Das spielt alle Migrationen der Reihe nach ein und legt die Testkonten unten an. Nur für ein neues, leeres Projekt; nie gegen das gehostete Projekt des Teams, dessen Schema schon steht.
5. Weitere Admins im SQL-Editor anlegen: `insert into public.admins (user_id) select id from auth.users where email = '…';`.
6. Projekt-URL und den **Publishable Key** (`sb_publishable_…`) in `Secrets.xcconfig` eintragen:
   ```xcconfig
   SUPABASE_URL = https:/$()/<project-ref>.supabase.co
   SUPABASE_ANON_KEY = sb_publishable_…
   ```
   `https:/$()/` genau so lassen: In einer xcconfig beginnt `//` einen Kommentar. Das Datenbankpasswort, einen Secret Key oder den Service-Role-Key nie in die App oder in Git schreiben.

**Zugriffsregeln:** Jede Tabelle hat Row-Level-Security. Stufen pro Projekt, Haus oder Raum: Admin, verantwortlich, Mitglied, extern, keine; die höchste zutreffende Stufe gilt, und Freigaben wirken nach unten weiter. Die Policies im Storage-Bucket nutzen dieselben Stufen über `storage_can_read`, `storage_can_write` und `storage_can_delete`.

**Serverseitige Funktionen (RPCs):** `grant_access` und `revoke_access` zum Teilen, `set_comment_hidden` für Admins, `scope_level` und `project_level` für die eigene Stufe, `is_admin` und `is_active_user`. Edge Functions gibt es keine.

**Seed-Daten** (`supabase/seed.sql`): ein „Demo project“ mit dem Haus „Main building“, den Räumen „Kitchen“ (mit Beschreibung, Maßen und einem Kommentar mit Antwort) und „Workshop“, und fünf Testkonten für jede Rechtestufe. Passwort für alle: `sitescope-local-2026!`. Nur für Test-Instanzen gedacht.

| Konto | Rolle | Stufe |
|---|---|---|
| `admin@sitescope.test` | Administrator | 4 |
| `manager@sitescope.test` | verantwortlich für „Demo project“ | 3 |
| `member@sitescope.test` | Mitglied („Bearbeiten“) auf „Demo project“ | 2 |
| `viewer@sitescope.test` | extern („Nur ansehen“) auf „Main building“ | 1 |
| `outsider@sitescope.test` | keine Freigabe | 0 |

**Lokaler Stack:** `supabase start` startet Postgres, Auth und Storage in Docker, und `supabase db reset` baut die Datenbank aus den Migrationen neu und lädt die Seed-Daten. Am 8. Dezember 2026 lokal geprüft: alle Migrationen laufen durch, und die fünf Konten sehen genau das, was ihre Stufe erlaubt (der Außenstehende nichts). Die App nimmt nur `https`-URLs an und kann den lokalen Stack deshalb nicht direkt nutzen.

## Automatisierte Tests

Kein Test braucht ein Konto, eine `Secrets.xcconfig` oder das gehostete Backend.

| Ordner | Testart | Was getestet wird | Framework |
|---|---|---|---|
| `sitescopeTests` | Unit | Regeln und Berechnungen in `Core/`: Rechte, Eingabegrenzen, Geometrie, Scan | XCTest |
| `sitescopeAppTests` | Integration | Sync, Speichern, Server-Client und ViewModel gegen ein Supabase im Speicher; AR- und 3D-Darstellung | XCTest |
| `sitescopeUITests` | UI/End-to-End | Sechs Abläufe durch die echte App, gegen dasselbe Supabase im Speicher (`FakeSupabase`) | XCTest mit XCUIAutomation |
| `supabase/tests` | Datenbank | Die Zugriffsregeln (Row-Level-Security) in einer echten, lokalen Datenbank | pgTAP |

**Schnell, ohne Simulator** (Unit- und die meisten Integrationstests):

```sh
swift test
```

**Alles auf dem Simulator**, mit UI-Tests (dauert einige Minuten):

```sh
xcodebuild -project sitescope.xcodeproj -scheme sitescope -destination 'platform=iOS Simulator,name=iPhone 17' test
```

Gibt es keinen iPhone-17-Simulator, geht jeder andere iPhone-Simulator. Die Abläufe der UI-Tests:

- Anmelden mit falschem (Fehlerfall) und richtigem Passwort
- Projekt, Haus und Raum anlegen, Raum umbenennen und löschen
- Raum ohne Verbindung anlegen (Fehlerfall), App beenden, wieder öffnen, hochladen
- Wer nur ansehen darf, kann nichts ändern
- Ein Projekt teilen: unbekannte E-Mail (Fehlerfall), dann die richtige; die andere Person sieht es
- Einen Kommentar schreiben

**Zugriffsregeln der Datenbank** (braucht Docker und die Supabase-CLI):

```sh
supabase start && supabase db reset --local && supabase test db
```

Vor dem Committen formatieren und linten:

```sh
swift format --in-place --recursive sitescope sitescopeTests sitescopeAppTests sitescopeUITests Package.swift
```

```sh
swift format lint --strict --recursive sitescope sitescopeTests sitescopeAppTests sitescopeUITests Package.swift
```

## Bedienung

Die App ist auf Englisch und Deutsch; die Beschriftungen unten sind die deutschen.

1. **Account.** Registrieren oder anmelden; ohne Account lässt sich die App nicht nutzen.
2. **Struktur.** Mit **+** ein Projekt anlegen (man wird dafür verantwortlich), dann Häuser und darin Räume hinzufügen.
3. **Scannen.** In einem Raum **Raum scannen** tippen. Der Scan-Coach führt Schritt für Schritt: Boden oder Decke, die Wände, dann einige Standorte und Blickrichtungen. An jeder Ansicht mit Struktur etwa eine Sekunde stillhalten und auf Möbel oder Türrahmen zielen, nicht auf leere Wände. Wenn der Raum bereit ist, **Fertig** tippen. **Scan-Optionen** zeigt den Fortschritt und kann ein Ansichtsfoto sichern.
4. **Zeichnen.** **In AR zeichnen** erkennt zuerst den Raum wieder: dem Pfeil folgen und auf dieselben Details schauen wie beim Scan, das gespeicherte Ansichtsfoto hilft dabei. Danach Linien, Formen (Rechteck, Kreis oder Dreieck) oder Fotos auf eine Fläche zeichnen, in acht Farben. Alles sichert sich selbst. Mit **Auswählen** eine Zeichnung antippen: ziehen verschiebt sie, der Papierkorb oben rechts löscht sie, unten lassen sich Farbe oder Größe ändern.
5. **Raum ansehen.** **In AR ansehen** zeigt die Zeichnungen im echten Raum. **In 3D ansehen** zeigt den Raum überall als Modell; **Exportieren** teilt ihn als USDZ oder OBJ.
6. **Kommentare.** Projekte, Häuser und Räume haben Kommentare mit Text, Foto oder Sprachnachricht und Antworten. Sie brauchen eine Internetverbindung.
7. **Teilen.** Im Abschnitt **Personen** eines Projekts, Hauses oder Raums über **Personen hinzufügen** Leute mit **Bearbeiten** (Räume, Scans und Zeichnungen anlegen und ändern) oder **Nur ansehen** hinzufügen. Eine Freigabe für ein Projekt oder Haus gilt für alles darin.
8. **Offline.** Räume funktionieren offline. Die untere Leiste zeigt Änderungen, die warten oder nicht hochgeladen werden konnten. Eine solche Zeile nach rechts wischen oder im Menü **Erneut hochladen** wählen, um sie noch einmal zu senden. **Einstellungen** listet alle fehlgeschlagenen Änderungen.
9. **Verwaltung.** Admins verwalten Personen unter **Einstellungen → Verwaltung**. **Einstellungen → Sprache** wechselt nur für diese App zwischen Englisch und Deutsch.

## KI-Nutzung

Vollständige Aufzeichnung: [docs/AI_USAGE.md](docs/AI_USAGE.md).

**Werkzeuge:** OpenAI Codex bis 31. Oktober 2026, für große Teile des Swift-, SwiftUI- und ARKit-Codes, die Supabase-Migrationen, Tests und Doku. Claude Code ab 31. Oktober 2026, für Reviews (Performance, App-Lebenszyklus, MVVM), Refactoring, Doku und die Planung der Tickets.

**Wie wir generierten Code geprüft haben:** Kompilieren mit strikter Concurrency, deterministische Unit-Tests, UI-Tests, Screenshots und Code-Review. Diese Prüfungen beweisen nicht, dass AR auf einem echten iPhone oder das Live-Backend funktioniert; dafür gibt es die manuellen Tests in [docs/DEVICE_TESTING.md](docs/DEVICE_TESTING.md).

**Beispiele für generierten Code, den wir korrigiert oder verworfen haben:**

- Gleichzeitige Snapshot-Anfragen beim Zeichnen auf einer festgehaltenen Ansicht: Ein verspäteter Callback konnte eine gültige Zeichenfläche löschen. Korrigiert, sodass veraltete und doppelte Anfragen abgewiesen werden, mit einem Test für die Reihenfolge.
- Ein Layout der AR-Werkzeugkarte mit `ViewThatFits` hätte ihren Zustand zurückgesetzt und geflackert, und ein Test rief eine Hilfsfunktion auf, die es nicht gab. Vor dem Commit verworfen; stattdessen wurde die View aufgeteilt und der Test gegen die echte API neu geschrieben.
- Die Scan-Miniatur war unsichtbar, bis ihre Animationsuhr lief, während die Layout-Tests trotzdem bestanden. Sie zeichnet vorhandene Geometrie jetzt sofort, mit einem Pixel-Test.

Die Commits dieser Beispiele stammen aus der Zeit, bevor die Historie am 5. November 2026 zusammengefasst wurde, und sind in diesem Repository nicht enthalten.

### Persönliche Reflexionen

#### David Westhauser

**Werkzeuge:** OpenAI Codex am Anfang des Projekts, danach vor allem Claude Code im Terminal. Ich habe die KI für Code, Reviews, Tests, Doku und das Schreiben der Tickets genutzt. Entschieden haben wir selbst, was gebaut wird und wie die Datenbank aussieht; die KI hat danach gearbeitet. Was die KI baute, habe ich im Simulator und auf dem iPhone ausprobiert und zurückgemeldet, was nicht passt.

**Beispiele, wo ich KI-Code korrigiert oder verworfen habe:**

- **Datenbank an das Modell der KI angepasst (27. November 2026).** Beim Anbinden von Supabase hat die KI das gehostete Datenbankschema an ihr eigenes Datenmodell angepasst, statt die App an unser Schema. Das wollte ich so nicht. Ich habe das gestoppt, den alten Stand wiederherstellen lassen und festgelegt: Die KI ändert die Datenbank nicht selbst, sondern schreibt nur auf, was sich ändern müsste. Daraus wurde Ticket T-029 (`97ebef6`, `95b4a5c`); die Änderungen haben wir danach selbst geprüft und eingespielt.
- **Zeichnen mit automatisch verbundenen Strichen verworfen (8. Dezember 2026).** Die KI hatte Flächen aus angetippten Punkten gebaut, die automatisch verbunden wurden. Auf dem iPhone war das unbrauchbar. Ich habe stattdessen einfache Formen verlangt (Rechteck, Kreis, Dreieck), die waagerecht an der Wand ausgerichtet sind und nicht an anderen Zeichnungen einrasten (`3491aa6`).
- **Unnötige Hinweistexte und zu wenig Führung beim Scannen (8. Dezember 2026).** Die KI hatte Texte eingebaut, die nur das Selbstverständliche sagen („wird sofort umgestellt“, „zum Löschen wischen“). Ich habe sie entfernen lassen. Außerdem half der Scan-Bildschirm auf einem iPhone ohne LiDAR nicht genug; nach meinem Test kamen ein großer Pfeil, Schritte und eingefärbte Flächen dazu (`c3f380b`).
- **Links in den E-Mails führten auf `localhost` (8. Dezember 2026).** Die automatischen Tests waren grün, aber beim echten Ausprobieren öffneten der Bestätigungs- und der Passwort-Link eine leere `localhost`-Seite. Danach wurde der Redirect auf `sitescope://auth` umgestellt, sodass die Links die App öffnen (`99c2e74`).

**Was ich daraus mitnehme:** Grüne Tests heißen nicht, dass etwas auf dem iPhone funktioniert. Aufgaben mit Folgen außerhalb des Codes, wie Änderungen an der Datenbank, gebe ich der KI nur mit klaren Grenzen. Und ich habe die KI immer wieder ausgebremst, wenn sie unnötige Tests oder Texte geschrieben hat.

#### Leonard Aichele

*folgt*

## Dokumentation

Die Dokumente in `docs/` sind auf Englisch.

| | |
|---|---|
| [docs/README.md](docs/README.md) | Übersicht der Doku |
| [docs/REQUIREMENTS.md](docs/REQUIREMENTS.md) | Anforderungen und Bewertung |
| [docs/STATUS.md](docs/STATUS.md) | Was fertig ist und was fehlt |
| [docs/tickets/](docs/tickets/) | Tickets |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Codestruktur (MVVM-Schichten) und räumlicher Vertrag |
| [docs/CONVENTIONS.md](docs/CONVENTIONS.md) | Codestil, Namen, Formatter und Linter |
| [docs/BACKEND_SETUP.md](docs/BACKEND_SETUP.md) | Supabase einrichten und die App konfigurieren |
| [docs/DATABASE_API.md](docs/DATABASE_API.md) | Datenbankmodell, Rechte und API |
| [docs/DEVICE_TESTING.md](docs/DEVICE_TESTING.md) | Manuelle Tests auf dem iPhone |
| [docs/AI_USAGE.md](docs/AI_USAGE.md) | KI-Nutzung und Korrekturen |
