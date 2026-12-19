# Field Visits (`works_without_signal`)

An offline-first Flutter app for field agents visiting small shops in areas with spotty connectivity.

## What's Included

### Core
- **Two focused screens**
  - **Today's Visits** ([today_visits_screen.dart](lib/screens/today_visits_screen.dart)): shows visits logged today with sync badges (`Pending`, `Retrying`, `Syncing`, `Synced`, `Not synced`), summary counts, pull-to-refresh, manual **Sync now**, and a **Simulated signal** switcher (`Online` / `Flaky` / `Offline`) so you can test offline behaviour right in the app.
  - **Log Visit** ([log_visit_screen.dart](lib/screens/log_visit_screen.dart)): thumb-friendly form with shop name validation, outcome chips (`Order placed`, `No order`, `Follow-up needed`, `Shop closed`, `New lead`), note field, and instant local-first saving.
- **Persistent local storage**: visits (and the selected simulated signal mode) are saved on the device via `shared_preferences` (`SharedPreferencesVisitRepository`) and survive app restarts.
- **Local sync stub & retry queue**:
  - Every new visit gets a client-generated ID (`v_<micros>_<hex>`) so retries are idempotent.
  - Visits are always persisted to disk **before** any upload attempt.
  - On app launch, any visit stuck in `Syncing` from an abrupt close/crash is reset to `Pending` and re-queued.
  - Transient failures retry automatically with exponential backoff (`2s -> 4s -> 8s`, capped at `maxRetries = 3`), then stay clearly marked `Not synced` with a per-visit **Retry** button and automatic flush when signal returns.
  - A single-flight sync loop coalesces concurrent triggers so duplicate uploads aren't fired in parallel.
  - Unsynced visits from previous calendar days remain queued and surface in a warning banner instead of silently disappearing when the day rolls over.

### Optional stretches implemented
- **Shop front photo**: attach an optional photo from camera or gallery (`image_picker`), copied into the app documents directory (`path_provider`) so the OS won't evict temporary camera cache files before sync.
- **Sync & retry tests**: unit tests in [sync_controller_test.dart](test/sync_controller_test.dart) cover restart persistence, exponential backoff scheduling, max-retry failure + manual retry recovery, crash recovery from `Syncing`, day filtering, and stub idempotency. Widget tests in [widget_test.dart](test/widget_test.dart) verify form validation, online syncing, offline saving, and automatic recovery when back online.
- **Screen recording**: [demo/app_demo.mp4](demo/app_demo.mp4) (emulator walkthrough showing offline logging, force-stop restart persistence, and automatic sync on reconnect).

## How to Run

Requires Flutter (Dart SDK `^3.12.2`).

```bash
flutter run
```

Run static analysis and tests:

```bash
flutter analyze
flutter test
```

## Project Layout

```text
lib/
  main.dart                       # App wiring & Material 3 theme
  models/visit.dart               # Visit, VisitOutcome, SyncStatus, JSON mapping
  data/
    visit_repository.dart         # Persistence interface + SharedPreferences store
    photo_storage.dart            # Copies picked photos into app documents dir
    sync_client.dart              # Sync interface + simulated Online/Flaky/Offline stub
  state/visit_controller.dart     # Local-first save, FIFO queue, exponential backoff
  screens/
    today_visits_screen.dart      # Screen 1: Today's visits & signal controls
    log_visit_screen.dart         # Screen 2: Log a shop visit form
  widgets/
    sync_status_badge.dart        # Clear sync status pill
    visit_card.dart               # Visit card with photo preview & retry action
test/
  sync_controller_test.dart       # Sync, persistence, backoff, and recovery tests
  widget_test.dart                # End-to-end widget tests for both screens
```

## What I'd Change / Do Next

**One thing I'd change:** Replace the single JSON blob in `SharedPreferences` with **SQLite (Drift)** so updates touch a single row instead of rewriting the full list on every state change, and writes are atomic under sudden power loss.

**Next steps for production:**
1. **Real connectivity + background sync**: pair `connectivity_plus` with WorkManager (Android) / BGTaskScheduler (iOS) so queued visits flush even when the app isn't open.
2. **Real API & two-phase photo upload**: replace `StubSyncClient` with an authenticated HTTP client using an `Idempotency-Key` header, uploading shop-front photos via presigned URLs separately from visit metadata.
3. **Visit history & editing**: add a toggle to browse previous days and edit unsynced visits before upload.
4. **Conflict & auth expiry handling**: distinguish `401`/`4xx` (needs sign-in or user fix) from transient `5xx`/network errors so unrecoverable requests don't burn retries.
