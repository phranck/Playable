---
Projekt: Playable
Beschreibung: Playable ist ein macOS/Linux Multiplatform Podcast und Radio Player
Status: Greenfield - Entwicklung startet
---

# Playable

## IST-Status

## SOLL-Status (Finales Ziel)
- Umsetzung mit Kotlin + Compose Multiplatform
- macOS 15+ (Sequoia) App in SwiftUI
- App Store Distribution
- Dark/Light Mode Support
- iCloud aehnlicher Sync (States, Settings, Favorites), der auf macOS und Linux funktioniert
- Auto-Login via Keychain (adäquate Lösung unter Linux)
- Podcast & Radio Streaming
- Keyboard Shortcuts (Media Keys + erweitert)

## Projekt Beschreibung

Playable ist ein macOS/Linux Multiplatform Podcast und Radio Player. Seine Podcast-Stream URLs bezieht er aus einem Parse-Server Backend. Radio Stationen sollen aus einer qualitativ hochwertigen Quelle kommen.

Playable ist eine macOS/Linux Multiplatform App, geschrieben in Kotlin. Sie soll ein modernes und frisches UI haben, in die jeweiligen Plattformen bestens integriert.

## Technische Anforderungen

Die Architektur soll "Package" basiert sein. Das heisst, alle wichtigen Komponenten (UI Controls, Parse-Backend, Radio Funktionalitaet, App Foundation etc.) sollen in eigene "Packages" ausgelagert werden.

Die Code-Basis muss folgende Anforderungen erfuellen:
* Ausrichtung des Quellcodes auf Lesbarkeit
* Umfassende Code Dokumentation auf Englisch (DocC)
* Unbedingte Vermeidung von Redundanzen. DRY ist oberstes Prinzip!
* Keine "God" Classes/Structs
* Class/Struct Funktionalitaet in Extensions auslagern (vorzugsweise in separate Files)
* App States und Settings sollen fuer andere Playable Clients geshared/synced werden
* Das Backend sendet silent Pushnotifications, welche ueber den Status der Streams informieren (`live`, `offline`, `online`, `preshow`, `postshow`, `break`, `test`)

## Funktionen

Fuer die Podcasts gibt es verschiedene Moeglichkeiten diese zu filtern:

* Live: Das sind alle Podcast-Streams, die gerade dabei sind live zu streamen (Daten kommen vom Parse Backend)
* Trending: Streams, welche die letzte Zeit am aktivsten waren
* Alle: Alle verfuegbaren Streams (Infos kommen vom Parse Backend)

Die App muss eine Login-Moeglichkeit bieten (Login am Parse-Backend).
Die App soll eine Suchfunktion haben, mit der ich nach Streams suchen kann (in den Parse-Daten).
Der Benutzer soll einezelne Apps fuer sich als Favoriten markieren koennen (Infos dazu werden unter seinem Benutzer im Backend hinterlegt)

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
- Mach mir Vorschlaege, was es gibt

### Sync
- Ich benoetige einen Service/SDK, welches fuer beide Plattformen beidermaßen geeignet ist. App States, Settings, Favoriten, Play-Session sollen plattformuebergreifend gesynced werden

### Technische Highlights
- **macOS 15+ (Sequoia)** - Bestmoegliches, modernes macOS UI Design.
- **aktuelle Linix Distros** - Bestmoegliches, modernes Linux UI Design.
- **Package-basierte Architektur** - Saubere Separation of Concerns.
- **Parse REST API** - Parse Server bietet ein [REST API](https://docs.parseplatform.org/rest/guide/).

## Projektumsetzung

Ich moechte eine macOS/Linux Multiplattform App bauen. Wenn es Fragen gibt, stelle sie mir. Wir werden das Projekt gemeinsam besprechen und umsetzen. Ich bin Product-Owner und du bist ein erfahrener macOS und Linux Entwickler. Du hast exzellente Kenntniss in Kotlin und diverser, plattformübergreifender Frameworks/SDKs, und du bist ein exzellenter UI Designer.

Erstelle einen Plan fuer die Umsetzung. Wir werden das Projekt gemeinsam iterativ zuende fuehren. Leg dir eine Datei an, in der du kontinuierlich den aktuellen Fortschritt dokumentierst, um jederzeit blitzschnell wieder einsteigen und weitermachen zu koennen.