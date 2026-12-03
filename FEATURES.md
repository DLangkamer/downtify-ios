# Feature map (for porting into other Downtify iOS clients)

All code is GPL-3.0 and can be reused under that license. Paths are relative to `Downtify/`.
These files were written against a single-`AppState` architecture, so porting means adapting
them, not copying. Nothing here has automated tests.

| Feature | Where | Server routes / notes |
|---|---|---|
| Sleep timer | `Core/AppState.swift` (`setSleepTimer`, `sleepEndsAt`), `Views/PlayerViews.swift` | Local only. Presets plus "end of track". |
| Siri / Shortcuts (App Intents) | `Intents.swift` | `PlaylistEntity`, play-playlist and shuffle intents, `AppShortcutsProvider`. |
| Automatic offline rules | `Views/AutoOfflineView.swift`, `AppState.syncAutoOffline` | Keeps favorites / most played on device within a storage limit. Settings in UserDefaults. |
| Smart playlists | `AppState.SmartList`, `smartIds(_:)`, `Views/HomeView.swift` | Built from local play stats: most played, recent, decade filter in the library. |
| Edit track metadata | `Views/MetadataSheet.swift`, `Core/ClientExtras.swift` | `PATCH /api/v1/tracks/{id}/metadata` |
| Monitor (artists, playlists) | `Views/MonitorViews.swift`, `Core/ClientExtras.swift` | `/api/monitor/*`. Mutations are USER-scope: a device token gets 403, so the app signs in separately with `POST /api/auth/login` and keeps that cookie in its own URLSession. Optional "account" mode in Settings. |
| Wanted list | `Views/WantedView.swift` | `/api/monitor/wanted*` (same user-scope note). |
| Buy links | `Views/CollectionViews.swift` (`BuyLinksSheet`), `Core/ClientExtras.swift` | `/api/buy` |
| Artwork-tinted player | `Core/Palette.swift` (`PaletteCache`), `Views/PlayerViews.swift` | Dominant color computed from the cover, cached. |
| Large album/playlist headers | `Views/CollectionViews.swift` (`CollectionHeader`, `TintBackground`) | UI only. |
| Launch screen + splash | `Views/SplashView.swift`, `project.yml` (`UILaunchScreen`) | Black launch screen with logo, so there is no white flash. |
| CarPlay | `CarPlay/*`, `Config/Downtify.entitlements` | Needs Apple's `com.apple.developer.carplay-audio` entitlement; only enabled for simulator builds. |
| Server discovery | `Core/ServerDiscovery.swift` | Bonjour via `NetServiceBrowser`. |
| Lyrics (LRC) | `Views/LyricsView.swift`, `Core/Models.swift` (LRC parser) | `/api/v1/tracks/{id}/lyrics` |
| Playlist editing | `Views/PlaylistViews.swift` | `/api/v1/playlists/*`: create, rename, delete, add/remove entries, `PUT /order`. |

## Notes learned while building

- The device token has CLIENT scope only. Anything that changes monitors or subscriptions needs a web session.
- A request with `Authorization: Bearer ...` ignores the session cookie, so the web session uses a
  separate `URLSession` with its own cookie storage and no Authorization header.
- Requests without an `Origin` header pass the server's same-site check.
