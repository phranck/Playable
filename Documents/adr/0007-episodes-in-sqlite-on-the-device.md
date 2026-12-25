# Episodes are read from feeds on the device and kept in SQLite

Playable reads the feeds itself and stores podcasts, episodes, the queue and positions in SQLite with full-text search, both part of macOS and iOS. If two devices change the same entry, the later change counts; for a listening position the furthest one does.

## Considered options

- Core Data with CloudKit mirroring: rejected, because full-text search and the size of the directory need direct access, and because our rule for positions differs from its merge policies.
- A feed service: rejected, because it would learn what somebody listens to.
