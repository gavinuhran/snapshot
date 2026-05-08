# Snapshot

Snapshot is a single-day camera. Capture a photo or video, it's auto-uploaded to your Google Photos library, and the on-device roll only ever shows what you've taken **today**. Once the date rolls over, the local copy is gone — Google Photos is the canonical archive.

The goal: keep the ergonomics of an unfiltered camera app, but treat the device as scratch space. No long-tail clutter on your phone; every yesterday lives in one place.

---

## Philosophy

Snapshot is **not**:
- A traditional camera roll
- A backup tool that supplements iOS Photos
- A social/sharing app

Snapshot **is**:
- A capture surface with a 24-hour local lifespan
- A direct pipe into Google Photos
- A way to stop curating and start capturing

Each calendar day starts empty. By the time you flip the page, everything you shot is already on Google Photos.

---

## Core Features (v0.1)

- Photo capture (JPEG)
- Video capture (QuickTime)
- Front / back camera toggle
- Auto / on / off flash + torch
- Tap-to-focus / expose
- Pinch-to-zoom (clamped to device range)
- Today-only roll view with upload status badges
- Full-screen photo viewer + AVKit video player
- Google Photos OAuth (PKCE) + automatic upload pipeline
- Serial upload coordinator with exponential backoff
- Daily rollover that purges only items already uploaded
- Pending items survive rollover and keep retrying until success

---

## How It Works

1. User opens the app. If signed out, the Google sign-in screen appears.
2. After OAuth (`ASWebAuthenticationSession` + PKCE), tokens land in the Keychain.
3. Camera screen brings up the live `AVCaptureSession`.
4. Each capture writes a file to:
   ```
   Documents/Media/<YYYY-MM-DD>/<uuid>.<jpg|mov>
   ```
5. The `UploadCoordinator` drains pending items into Google Photos:
   - `POST /v1/uploads` (raw bytes) → upload token
   - `POST /v1/mediaItems:batchCreate` → media item id
6. `TodayRollView` only renders items whose `dayKey == today`.
7. On launch / foreground, `DailyRolloverEngine`:
   - Purges items where `dayKey != today` **and** status is `.uploaded`.
   - Leaves un-uploaded items in place so they can finish their retry loop.

---

## Architecture

- Swift + SwiftUI, iOS 16+
- `AVCaptureSession` for capture; `AVCaptureVideoPreviewLayer` for preview
- `ASWebAuthenticationSession` for OAuth
- Keychain for token storage
- `URLSession` for the Google Photos REST calls
- One composition root: `AppEnvironment`

```
Snapshot/
  SnapshotApp.swift
  Info.plist
  Assets.xcassets/
  Models/        MediaItem · MediaKind · UploadStatus · CameraMode
  Engine/        AppEnvironment · CaptureService
                 GoogleAuthService · GooglePhotosClient
                 UploadCoordinator · DailyRolloverEngine
  Persistence/   MediaStore · AuthStore · EventLogger
  Extensions/    Date+DayKey · URL+Files
  Views/         RootView · CameraView · CameraPreviewView
                 TodayRollView · MediaDetailView · SignInView
                 MediaThumbnailLoader
SnapshotTests/   DateDayKeyTests · DailyRolloverEngineTests
```

The decision logic for the daily rollover is intentionally split — `DailyRolloverEngine.evaluate(...)` is a pure function and is unit-tested directly; `DailyRolloverRunner` is the side-effecting wrapper that mutates the live `MediaStore`.

---

## Setup

### 1. Tooling

```sh
brew install xcodegen
```

### 2. Google Cloud configuration

1. Create (or pick) a Google Cloud project.
2. Enable the **Photos Library API**.
3. **APIs & Services → Credentials → Create Credentials → OAuth client ID**.
   - Application type: **iOS**
   - Bundle ID: `com.gavinuhran.Snapshot` (or your override)
4. Note the **Client ID** and the **iOS URL scheme** (the *reversed* client ID, e.g. `com.googleusercontent.apps.123456789-abcdef`).

### 3. Wire credentials into the build

Edit `project.yml` and `Snapshot/Info.plist` and replace the three placeholder strings:
- `YOUR_GOOGLE_OAUTH_CLIENT_ID.apps.googleusercontent.com` → full Client ID
- `com.googleusercontent.apps.YOUR_REVERSED_CLIENT_ID` (×2) → reversed Client ID

### 4. Generate + open the Xcode project

```sh
xcodegen generate
open Snapshot.xcodeproj
```

### 5. Run

Pick a physical iOS device target and Run. (The simulator has no camera, so you'll see the permission screen but nothing to capture.)

---

## Permissions

- `NSCameraUsageDescription` — needed for `AVCaptureSession` video input.
- `NSMicrophoneUsageDescription` — needed for the audio track on video captures.

Both are declared in `Info.plist`.

---

## Daily Rollover Semantics

| Situation                                  | Behavior                                       |
|--------------------------------------------|------------------------------------------------|
| Item from today, any status                | Visible in today's roll. Always kept.          |
| Item from a prior day, status `.uploaded`  | Purged from disk + index on the next rollover. |
| Item from a prior day, not yet `.uploaded` | Kept on disk; not visible; upload keeps retrying. |

Rollover is evaluated:
- On app launch.
- On `UIApplication.didBecomeActiveNotification`.

If the app stays open across midnight, the foreground hook handles the transition the next time the user returns to the app.

---

## Logging

`EventLogger` emits structured `os_log` entries under the
`com.gavinuhran.Snapshot` subsystem with categories like:

- `authStart` / `authSuccess` / `authFailure`
- `captureSucceeded` / `captureFailed`
- `uploadStart` / `uploadSucceeded` / `uploadFailed`
- `rolloverEvaluated` / `rolloverPurgedItem` / `rolloverSkippedPending`

Filter in Console.app or via `log stream --predicate 'subsystem == "com.gavinuhran.Snapshot"'`.

---

## Roadmap

- Live capture grid alignment (iOS Camera-style)
- Optional HDR + ProRes toggles
- Manual upload retry per item
- Background upload session so retries continue when the app is suspended
- Configurable "day boundary" (some users want 4 AM rollover, not midnight)
- Multi-account support

---

## Product Statement

A camera that empties itself every morning.
