# Playable - Session Handoff

## Status: PLAN APPROVED ✅

**Full Plan:** `/Users/phranck/.claude/plans/memoized-booping-backus.md`

---

## Was wurde gemacht:
1. ✅ Projekt.md analysiert (Greenfield project)
2. ✅ Architektur geplant (Kotlin Compose Multiplatform, MVI Pattern)
3. ✅ Tech Stack definiert (Ktor, kotlinx.serialization, Koin, Room)
4. ✅ 3 Phasen Roadmap erstellt
5. ✅ Alle Entscheidungen mit User geklärt:
   - Parallel Multiplatform (macOS + Linux mit Compose, nicht separate native)
   - RadioBrowser API für Radiostationen
   - Dedicated Sync Service
   - Pure Compose (keine SwiftUI Wrappers)
   - Agile Timeline (week-by-week, kein fixes Deadline)

---

## Nächster Schritt: Phase 1 Implementation starten

**Phase 1 Goals:** Foundation + MVP (Gradle Setup → Parse Client → Auth → Podcast List → Audio Playback)

**First Task:** Gradle Multiplatform Setup + build.gradle.kts

### Phase 1 Tasks (6 Tasks):
1. ✅ Gradle Multiplatform Setup
2. ✅ Parse API Client
3. ✅ Authentication (Keychain/SecretService)
4. ✅ Podcast Listing
5. ✅ Audio Playback
6. ✅ Basic UI (Theme, Navigation, Screens)

---

## Kritische Backend Daten:
- **Parse Server:** parse-server.podlive.io/parse
- **App ID:** steht in `Parse.plist`
- **Client Key:** steht in `Parse.plist`

---

## Architecture Overview:
```
shared/                  # Multiplatform Kotlin
├── domain/              # Business Logic
├── data/                # API + DB Layer
├── presentation/        # MVI State Management
├── auth/                # Keychain/SecretService
├── audio/               # AVPlayer (macOS) / MediaPlayer (Linux)
└── sync/                # Cross-Platform Sync

composeApp/              # Shared Compose UI
├── ui/screens/
├── ui/components/
├── ui/theme/
└── navigation/

build.gradle.kts         # Root config
```

---

## Zu beachten:
- Parse Push Notifications mit Status: live, offline, online, preshow, postshow, break, test
- Audio Formats: MP3, AAC, WAV
- Media Keys Support erforderlich
- Dark/Light Mode Support
- Keychain (macOS) / SecretService (Linux) für Token Storage

---

**Bereit für:** Phase 1 Implementation (Gradle Setup als erstes)