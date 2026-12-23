# FreeHarbor

A native macOS SwiftUI frontend for the local `qbittorrent-nox` WebAPI (`org.freeharbor.FreeHarbor`, [freeharbor.org](https://freeharbor.org)). All code in this directory is independent of the upstream C++/Qt sources and is licensed under the GNU General Public License v2.0 or later (GPLv2+).

## Requirements

- macOS 14 or later
- Xcode 15 or later (Swift 6 toolchain recommended)
- A built `../build/qbittorrent-nox.app/Contents/MacOS/qbittorrent-nox`
- Qt plugins from Homebrew (`qtbase`) during development

## Build and run

```sh
cd macos-app
./Scripts/run-app.sh
```

This builds and opens `.build/FreeHarbor.app` with `magnet:` and `.torrent` associations. For rapid UI iteration, `swift run FreeHarbor` also works, but direct executables do not register Launch Services handlers. Use `./Scripts/run-app.sh release` for an optimized build.

To regenerate `Resources/AppIcon.png` and `Resources/AppIcon.icns` from the master artwork (`Resources/AppIconMaster.jpeg` or `Resources/AppIconMaster.png`):

```sh
./Scripts/generate-icon.swift
```

## Release packaging & notarization

To build a self-contained Apple Silicon (`arm64`) `FreeHarbor.app` and `FreeHarbor-arm64.dmg` in `macos-app/dist/` with `qbittorrent-nox`, all Homebrew `.dylib` dependencies, and Qt TLS plugins bundled and relocated:

```sh
# Local ad-hoc verification build (no Developer ID required)
./Scripts/package-release.sh --adhoc

# Signed Hardened Runtime release build
DEVELOPER_ID_APP="Developer ID Application: Your Name (TEAMID)" \
  ./Scripts/package-release.sh

# Signed, notarized, and stapled release build
DEVELOPER_ID_APP="Developer ID Application: Your Name (TEAMID)" \
NOTARY_PROFILE="freeharbor-notary" \
  ./Scripts/package-release.sh --notarize
```

The script fails if any bundled binary or library retains a `/opt/homebrew` or `/usr/local` dependency or `LC_RPATH`. When `Contents/Resources/engine/qbittorrent-nox` and `Contents/Resources/engine/plugins` exist inside `FreeHarbor.app`, `EngineLocator` launches the bundled engine automatically and falls back to `../build/qbittorrent-nox.app` during local development.

The engine uses an isolated profile at `~/Library/Application Support/FreeHarbor/qbt-profile` (automatically migrating an existing legacy `~/Library/Application Support/QBitMac/qbt-profile` on first launch if present), defaults torrent downloads to `~/Downloads`, listens only on `127.0.0.1`, and chooses a free WebAPI port on every launch. Its one-session administrator password is read from engine output; it is never shown in the UI.

Closing the main window with the red button keeps FreeHarbor and the engine running, so downloads and seeding continue. Reopen the window from the Dock. Quitting with Cmd+Q stops the engine cleanly.

Environment overrides for development:

- `QBT_ENGINE_PATH`: absolute path to `qbittorrent-nox`
- `QBT_QT_PLUGIN_PATH`: absolute path to Qt's plugin directory
- `QBT_PROFILE_PATH`: absolute path to an isolated engine profile, useful for lifecycle testing

## Tests

```sh
swift test
QBT_RUN_ENGINE_TESTS=1 swift test --filter EngineEndToEndTests
```

The second command launches the real engine, logs in, reads a full sync snapshot and a delta, and verifies graceful shutdown. Unit tests do not need the engine.

## Targets

- `QBitAPI`: server connection, authentication, WebAPI models and commands, and incremental `sync/maindata` state. It has no SwiftUI dependency and supports remote HTTP(S) servers.
- `QBitMacCore`: local process lifecycle and polling state.
- `QBitMac`: native SwiftUI application.

The app includes a native Settings scene, an About FreeHarbor window with GPLv2+ attribution, an inspector with live overview/files/trackers/peers, drag-and-drop, and Launch Services handlers. `Resources/Info.plist` and `Scripts/package-app.sh` keep packaging independent of an Xcode project.

## Explore catalog

Explore provides search, category and needs-seeds filters, and one-click downloads from a curated legal catalog. It first tries the remote JSON URL configured in Settings → Explore (`https://freeharbor.org/catalog.json` by default). If the URL is unavailable or invalid, it falls back to the verified entries bundled in `Resources/catalog.json`.

To deterministically verify every entry in `Resources/catalog.json` (domain allowlist, live `sourceUrl`, real `.torrent` bencode SHA-1 `infoHash` & `sizeBytes`, and tracker/webseed liveness):

```sh
./Scripts/verify-catalog.py --verify Resources/catalog.json
```

The remote endpoint must return a document with this shape:

```json
{
  "version": 1,
  "entries": [
    {
      "id": "unique-id",
      "infoHash": "optional-hex-info-hash",
      "title": "Title",
      "category": "Linux",
      "sizeBytes": 1000000,
      "description": "Description",
      "license": "License",
      "sourceUrl": "https://example.com/project",
      "magnetOrTorrentUrl": "magnet:?xt=urn:btih:…",
      "tags": ["tag"],
      "needsSeeds": true
    }
  ]
}
```

The default remote URL (`https://freeharbor.org/catalog.json`) falls back to the bundled catalog when unreachable. `infoHash` is optional but recommended: it lets Explore mark matching torrents as already added, even when they were added outside Explore or before an app restart. Magnet hashes and the persisted Explore history are used as fallbacks.
