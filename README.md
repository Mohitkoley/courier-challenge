# Kerbwise Courier

Flutter courier challenge app with Android and iOS runners. The mock token and emulator URL are demo-only.

## Run on Android

Install Flutter and the Android SDK, start an Android emulator, and use Node.js 18 or newer. The project was tested with Flutter 3.47.3 and Dart 3.13.3. From this directory, start the included mock server:

```sh
node courier-server.js --real
```

In a second terminal, from the same directory:

```sh
flutter pub get
flutter run
```

Use `node courier-server.js` without `--real` for the calm Step 1 mock. The server uses port 4000, listens on all interfaces, and stores deliveries and idempotency keys only in memory. Restarting it resets its state. The Android emulator uses `http://10.0.2.2:4000` by default; pass `--dart-define=API_BASE_URL=<url>` to `flutter run` for a different reachable endpoint. A physical device needs an address reachable from that device. The mock's HTTP transport and embedded token are not production security.

## Verify

```sh
flutter analyze --no-pub
flutter test --no-pub
```

Before the mapper and background queue changes, the automated Flutter suite passed 39 tests, with two opt-in server integration tests skipped. Flutter analysis, the Android debug build and the iOS simulator build passed. The Android build emits Flutter/Gradle compatibility warnings, including a warning about Patrol's Kotlin Gradle plugin.

`test/patrol_widget_test.dart` uses Patrol Finders with Flutter's widget test runner and controlled API and storage fakes. It covers cash validation, paid completion, missing payment or phone data, storage failures, cached data, loading/empty/error states and stopped conflicts. It does not exercise native Patrol automation or a device network interruption.

Native Android Patrol tests are in `patrol_test/`. They use an isolated package, `com.example.courier_app.patrol`, because Android Test Orchestrator clears that package's data between tests. Set `COURIER_PATROL=1` for every Patrol build and test invocation; do not point the runner at the normal app package. With the Patrol CLI installed and an Android emulator running:

```sh
COURIER_PATROL=1 PATROL_ANALYTICS_ENABLED=false GRADLE_OPTS='-Dorg.gradle.project.android.builtInKotlin=true' patrol test -d emulator-5554 --target patrol_test/courier_test.dart --no-uninstall
```

Four native courier tests passed on the Android emulator: dialer, recovery after an in-device test server outage, reassignment conflict and 503 retry. They use Android's real file channel; the recovery test recreates the Flutter app in the same process. Separately, a real-mode mock check disabled emulator Wi-Fi and mobile data, queued a paid delivery, force-stopped and relaunched the isolated app, restored connectivity and confirmed the completion reached the server. After adding connectivity monitoring, another emulator check queued a cash delivery offline and confirmed it synced automatically when network access returned. The emulator's network settings were restored afterward. This is limited to one emulator, not comprehensive device or iOS coverage.

The separate `patrol_test/storage_test.dart` checks ordered native storage writes and passed on Android after the background queue change. Run it with the same command, replacing the target path. The iOS simulator build passed after that change; iOS storage behavior was not retested.

Host-side client tests passed against separately started calm and `--real` mock servers; offline transport and restart were simulated using an in-memory store. The iOS simulator launched the delivery screen without the storage error, but no API was available.

On an Android emulator against the real-mode mock, the list displayed 60 stops, the dialer opened with a customer number, a paid completion succeeded, and a cash completion rejected an incorrect amount before accepting the exact amount. The mock confirmed both completions. No call was placed. The separate network-loss and restart check is described above.

## Code structure

`lib/domain` contains delivery models, the delivery-reader contract and use cases for fetching deliveries, validating completion and checking the retry age. `lib/data` contains the shared HTTP client, API paths, delivery repository, delivery mapper and device storage channel. `lib/infrastructure` monitors network connectivity. The repository handles pagination and validates list and detail responses. `lib/application` manages request loading/data/error state, the cached list, serialized persistence, and the completion queue; `lib/presentation` contains the list and detail screens. The mapper preserves the existing on-device JSON format. State commits are serialized and rolled back on storage failure, while network calls remain outside the commit queue. Native file reads and writes run on serial background queues on Android and iOS; dialer actions stay on the main thread. The list builds rows lazily. Most Flutter tests use fake API and storage implementations, so they do not need the supplied server.

## Behavior

The list follows API cursors in pages of 25, caches responses, and displays all returned deliveries, including completed and other-date records, as required by Step 1. Tap a stop for the address, dialer, notes when retrieved, and completion. An entered cash value must equal the expected amount in pence; paid deliveries send zero. A completion is atomically saved on the phone before it is sent. Its random idempotency key and original payload are reused on retry; repeated taps cannot create another pending completion. The foreground app retries every 30 seconds and when resumed or refreshed, and honors numeric `Retry-After` on a 429. Conflicts and permanent errors stay visible with an instruction to keep app data and contact the office; they are not retried automatically. If storage fails while saving a conflict, it remains stopped in memory, but the app cannot guarantee that stop survives a process restart until the device can save it. The mock's delayed response after accepting a completion is safe while the idempotency key is retained.

When the operating system reports no network, the app displays an offline message. A connectivity change back to available prompts a sync while the app is open. This is advisory: a network interface does not guarantee the API is reachable, and requests, timeouts and the durable queue remain the source of truth.

When the network is unavailable, the last cached list and pending completions are designed to survive an app process restart. There is no background service: open the app to sync. A pending item is stopped for manual reconciliation at 20 hours, before the documented 24-hour key lifetime, or if the phone clock moves backward. This is a conservative heuristic, not a guarantee: a wrong or changing phone clock, app reinstall, server restart, or a real server whose idempotency retention differs can defeat it. The delivered timestamp also comes from the phone and can be wrong; the server's receipt time is distinct. Do not clear app data or uninstall with pending work.

## Known product and security limits

- Step 1 requires displaying the full list, although the brief asks for today only. The API exposes neither assignment ownership nor an authoritative business-day/time-zone field, so reliable courier-specific filtering needs server support. Offset-free timestamps are preserved rather than assigned a guessed time zone.
- Customer data, addresses and delivery notes are stored in app-private storage for offline use. Android backup is disabled; on iOS the storage directory is excluded from backup and files use protection after first unlock. The Android cache is unencrypted; iOS data protection depends on the device and passcode. There is no sign-in, account revocation, retention expiry or remote wipe. A production rollout needs an authenticated API, encrypted storage, retention and lost-device policy. No customer data is intentionally logged. Detail notes are retained across list refreshes once fetched, including offline; they can become stale because the API supplies no note version or expiry.
- The mock sends phone numbers and addresses over HTTP; cleartext support is only for local testing. The token is embedded and offers no production security.
- A missing/invalid amount or payment mode blocks completion. A missing phone disables calling. The customer-not-home instruction is to call the office; the API has no failure endpoint or office number.
- There is no map, assignment notification, or automated background sync. These need product/API support and were not part of the core flow. Step 3 materials include the supplied PR and log; the review and draft reply are in `REVIEW.md` and `REPLY.md`.

## Static server inspection

The supplied JavaScript wraps a base64/zlib payload and dynamically evaluates its decompressed source. It was decoded as text and inspected without execution. It creates an HTTP server, listens on the chosen port (default 4000) with no host argument, and therefore can bind non-loopback interfaces; it permits cross-origin requests. The payload contains no outgoing external network calls, filesystem writes, or subprocess creation. The wrapper loads Node's `zlib`, and the payload is limited by the wrapper to `http`; data and idempotency keys are in memory. This is a static finding, not a runtime verification.

See [DECISIONS.md](DECISIONS.md) for implementation decisions, Step 2 evidence and remaining device exercises.

On iOS, the Android emulator address `10.0.2.2` is not the simulator host. Supply an appropriate HTTPS endpoint with `--dart-define=API_BASE_URL=...`; the iOS transport settings were not changed to allow cleartext. A simulator may not have a phone app, so dialing must be checked on an iPhone. The app launched on the iPhone 17 Pro simulator after the Swift storage fix; the native storage test and calling remain unverified.

## AI contribution

OpenAI Codex assisted with implementation, tests, documentation, and review drafts. The user supplied requirements, constraints, and verification results; the project has not been submitted.
