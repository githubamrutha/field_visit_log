# Field Visit Log — Offline-First Shop Visit Tracker

A lightweight offline-first Flutter mobile app built for field agents visiting small shops in low-connectivity areas. Visits are persisted locally first so nothing is lost when signal drops, and a sync queue retries failed uploads with exponential backoff.

## Features Implemented

### Core
- **Two screens**:
  1. **Today's Visits** (`lib/screens/today_visits_screen.dart`): Displays visits logged today, sync summary (`synced / total`), per-visit sync status badges (`Pending sync`, `Syncing...`, `Synced`, `Sync failed`), and manual `Retry` / `Sync Now` actions.
  2. **Log Shop Visit** (`lib/screens/log_visit_screen.dart`): Captures **Shop Name**, **Visit Outcome** (`Order Placed`, `Visited - No Order`, `Shop Closed`, `Needs Follow-Up`), and **Visit Note**.
- **Local persistence across restarts**: Visits are serialized to device storage via `SharedPreferencesVisitStorage` (`lib/services/visit_storage.dart`) before any network call is attempted. Any visit left in `syncing` if the app is killed mid-flight is automatically recovered to `pending` on startup.
- **Real connectivity check + sync retry queue**: `DeviceConnectivityMonitor` (`lib/services/connectivity_service.dart`) checks both OS network interfaces (`connectivity_plus`) and upstream reachability before allowing uploads. When mobile data or Wi-Fi is off, visits stay in the local offline queue (`Pending sync`) and automatically upload to `StubSyncEndpoint` (`lib/services/sync_endpoint.dart`) as soon as internet connectivity returns. Transient server failures retry with capped exponential backoff.

### Stretches Included
- **Shop-front photo attachment**: Capture via camera/gallery (`image_picker`) or attach an in-memory generated sample storefront photo for quick testing on desktop/web; photos persist locally across restarts and expand in a preview dialog on tap.
- **Automated unit & widget tests**: Tests in `test/visit_sync_controller_test.dart` and `test/widget_test.dart` verify local persistence across simulated cold restarts, exponential backoff retry, crash recovery from `syncing`, today-only filtering, and the full UI log-and-sync flow.

## Run with One Command

Make sure [Flutter](https://docs.flutter.dev/get-started/install) (`>=3.7.10`) is installed, then run:

```bash
flutter run
```

To launch directly in Chrome (useful without an Android/iOS emulator):

```bash
flutter run -d chrome
```

## Run Tests

```bash
flutter test
```

## How to Verify Offline & Retry Behavior

1. Turn off mobile data and Wi-Fi (or enable Airplane Mode) on your device — the banner updates to **Offline • No internet connection**.
2. Tap **Log Visit**, enter a shop name, outcome, note (and optional photo), and tap **Save Visit**.
3. The visit saves to local storage and stays **Pending sync** (`Saved locally • Waiting for internet`), even if you close and reopen the app while offline.
4. Turn mobile data or Wi-Fi back on — the app detects internet recovery, switches to **Online • Connected**, and automatically syncs queued visits to **Synced**.

## Live Demo Hosting (GitHub Pages)

This repository includes `.github/workflows/deploy-web.yml`, which automatically runs `flutter analyze`, `flutter test`, builds the Flutter web bundle, and deploys it to GitHub Pages on every push to `main` or `master`.

After pushing this repo to GitHub:
1. Open **Settings → Pages** in your GitHub repository.
2. Under **Build and deployment → Source**, choose **GitHub Actions**.
3. Push to `main` (or trigger the workflow manually under **Actions**) to publish your live link at `https://<your-username>.github.io/<repo-name>/`.

## What I'd Change With More Time

- **Replace `SharedPreferences` JSON serialization with SQLite (`drift` or `sqflite`) + file-system photo storage**: Storing all visits and base64 thumbnails in a single key-value blob works well for a day's route, but SQLite with indexed queries (`created_at`, `sync_status`) and storing compressed image files on disk (uploaded separately via signed URLs) will scale cleanly to thousands of visits without bloating memory or hitting web `localStorage` quotas.
- **OS-level background sync (`workmanager` / `BGTaskScheduler`) and real connectivity monitoring**: Right now retries run while the app is foregrounded; pairing a persistent outbox table with OS background tasks and server-side idempotency keys (`Idempotency-Key: <visit.id>`) would guarantee uploads finish even if the agent pockets their phone immediately after logging.
