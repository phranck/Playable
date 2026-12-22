---
Projekt: Playable  
Beschreibung: Playable ist ein **macOS-only** Podcast- und Radio-Player mit **iCloud Sync**  
Status: Greenfield – Entwicklung startet  
---

# Playable

## IST-Status
- Greenfield: keine bestehende Implementierung

## SOLL-Status (Finales Ziel)
- **Swift + SwiftUI** (macOS only)
- **macOS 15+ (Sequoia)**
- Distribution über den **Mac App Store**
- **Dark/Light Mode** Support
- **iCloud Sync (CloudKit)** für:
  - App States
  - Settings
  - Favorites
  - Letzte Play-Session ("Resume")
- Auto-Login via **Keychain**
- Podcast- & Radio-Streaming
- Keyboard Shortcuts (Media Keys + erweitert)
- Silent Push Notifications (Status-Updates vom Backend)

## Projekt Beschreibung

Playable ist ein **macOS-only Podcast- und Radio-Player**, der sich nativ in macOS integriert und ein modernes SwiftUI UI bietet.

Die Podcast-Stream-URLs bezieht die App aus einem **Parse-Server Backend**. Radio-Stationen kommen aus einer qualitativ hochwertigen externen Quelle (siehe „Radio API“).

Ziel ist eine robuste, sehr schnelle und gut strukturierte Code-Basis, die sich langfristig erweitern lässt.

## Technische Anforderungen

### Architektur

Die Architektur ist **Swift Package Manager**-basiert. Alle wichtigen Komponenten werden in eigenständige Packages ausgelagert, z. B.:

- **PlayableApp** (App Target / Composition Root)
- **PlayableUI** (SwiftUI Screens, Controls, Design System)
- **PlayableFoundation** (Utilities, Logging, Shared Types)
- **ParseClient** (Networking, Models, Auth)
- **Streaming** (AVPlayer Wrapper, Playback State)
- **RadioCatalog** (Radio Source + Mapping in App-Model)
- **Sync** (CloudKit/iCloud Sync Layer)
- **Notifications** (Push Handling + Status Updates)

### Code-Qualität

Die Code-Basis muss folgende Anforderungen erfüllen:

- Ausrichtung des Quellcodes auf **Lesbarkeit**
- Umfassende Code-Dokumentation auf **Englisch (DocC)**
- Unbedingte Vermeidung von Redundanzen (**DRY** als oberstes Prinzip)
- Keine „God“ Classes/Structs
- Funktionalität in **Extensions** auslagern (vorzugsweise in separate Files)
- App States und Settings werden über **iCloud/CloudKit** geshared/synced
- Das Backend sendet **silent Push Notifications**, die über den Status der Streams informieren:
  - `live`, `offline`, `online`, `preshow`, `postshow`, `break`, `test`

## Funktionen

### Podcast-Listen / Filter

Für Podcasts gibt es mehrere Ansichten/Filter:

- **Live**: Alle Streams, die gerade live streamen (Daten kommen vom Parse Backend)
- **Trending**: Streams, die in letzter Zeit am aktivsten waren
- **Alle**: Alle verfügbaren Streams (Infos kommen vom Parse Backend)

### User-Features

- Login-Möglichkeit (Authentication via Parse Backend)
- Suchfunktion (Suche in den Parse-Daten)
- Favoriten:
  - Streams können als Favoriten markiert werden
  - Favoriten werden serverseitig dem Benutzer zugeordnet
  - Zusätzlich lokale/iCloud-optimierte Caches für schnelle UI-Reaktionen

## Backend & Externe Services

### Parse Server

- **URL:** parse-server.podlive.io/parse
- **Application ID:** steht in `Parse.plist`
- **Client Key:** steht in `Parse.plist`
- **Funktionen:** Podcast-Streams, User-Authentication, Favorites, Push-Notifications

### App Configuration

- **Bundle Identifier:** work.layered.playable
- **App Name:** Playable
- **Team ID:** (wird in Xcode konfiguriert)
- **Code Signing:** Automatic

### Audio Streaming

- **Format:** Progressive Download (AVPlayerItem mit direkter URL)
- **Unterstützte Codecs:** MP3, AAC, WAV
- **Offline:** Nicht unterstützt (nur Online-Streaming)
- **History:** Nur aktuelle Session (wird bei App-Neustart gelöscht)

### Radio API

Vorschläge für qualitativ hochwertige Radio-Quellen (Auswahl/Entscheidung folgt):

- **Radio Browser** (Community-Index, sehr viele Stationen)
- **TuneIn** (großes Verzeichnis, API-Zugang je nach Nutzung/Modell)
- **Eigener kuratierter Katalog** (kleiner, aber maximale Qualitätskontrolle)

### Sync

Die App synchronisiert plattformweit über **iCloud** (macOS-only, aber Multi-Mac/Multi-User Setup pro Apple-ID):

- **CloudKit** für strukturierte Daten:
  - Favorites
  - Last Played Stream / Resume State
  - Optional: Server-Cached „User Settings“

- **UserDefaults + NSUbiquitousKeyValueStore** für sehr kleine, einfache Settings (z. B. UI-Preferences)

Der Sync muss konfliktarm sein:

- "Last write wins" für triviale Settings
- Merge-Strategien für Favorites (Union)

### Technische Highlights

- **macOS 15+ (Sequoia)** – Bestmögliches, modernes macOS UI Design
- **SwiftUI** – nativ, performant, wartbar
- **Swift Package Manager Architektur** – saubere Separation of Concerns
- **CloudKit / iCloud Sync** – schnelle Übernahme von Favorites/State zwischen Macs
- **Parse REST API** – Parse Server bietet ein REST API: https://docs.parseplatform.org/rest/guide/

## Projektumsetzung

Wir bauen eine **macOS-only App in SwiftUI**. Du bist Product Owner, ich bin dein erfahrener macOS Swift Entwickler.

### Umsetzungsplan (Iteration / Milestones)

1. **Projekt-Setup & Architektur**
   - Xcode Projekt + SPM Package-Struktur
   - Baseline: Logging, Error Handling, Networking Layer

2. **Parse Client (Auth + Streams)**
   - Login/Session Handling
   - Modelle + Mapping
   - Stream-Listen (Live/Trending/Alle)

3. **Playback Engine**
   - AVPlayer Wrapper
   - Playback State + Now Playing / Media Keys
   - Basis-UX (Play/Pause, Next/Prev sofern sinnvoll)

4. **SwiftUI UI**
   - Navigation, Lists, Detail Views
   - Suchfunktion
   - Favorites

5. **iCloud Sync (CloudKit)**
   - Sync der Favoriten
   - Sync von Settings/Resume State
   - Konfliktverhalten definieren

6. **Push Notifications (Silent)**
   - Empfang + Verarbeitung
   - UI/Status Updates (z. B. Live-Badge, Stream Status)

7. **Polish & App Store Readiness**
   - Accessibility
   - Performance
   - App Store Guidelines Check
   - TestFlight / Release

### Fortschritt dokumentieren

Im Repository gibt es eine Datei **PROGRESS.md**, in der wir kontinuierlich festhalten:

- aktueller Stand
- offene Punkte
- nächste Schritte
- technische Entscheidungen (kurz, nachvollziehbar)

