# Decisions and findings

## Scope and priorities

Step 1 explicitly requires all 60 deliveries, so the app follows `next` until exhausted, requesting at most 25 per page, and displays every returned record. That takes precedence over the brief's request for today's deliveries; a production driver view needs a server-defined business day and a courier-scoped list. Detail shows the address, amount due, customer dialer, and notes when available. An unavailable phone or invalid payment details do not crash the list. A paid delivery has zero due; cash entry is validated in pence and must match exactly. Loading, empty and error states are separate, and cached records remain available on network errors.

The app saves a completion before attempting transmission, with a random key and stable original timestamp and amount. Concurrent attempts for the same delivery are rejected locally. Retries reuse the key; the queue survives a process restart and stays visible during sync or after a conflict. A 429 with a numeric `Retry-After` is delayed, 5xx and connection failures stay pending, and non-retryable responses require office reconciliation. Cached detail notes survive a list refresh and remain available offline, but may be stale because the API provides no note version or retention policy. A 20-hour cutoff leaves margin against the notes' 24-hour idempotency lifetime, but cannot establish key validity if the device clock is inaccurate, changed, or if the server restarts. The app must not silently resend old uncertain completions. Conflicts stop in memory if saving the conflict fails; that stop cannot be guaranteed across a restart when the device cannot persist the response. Resolve storage failures and reconcile with the office before restarting or retrying.

An infrastructure connectivity monitor displays an offline indication and prompts sync when a network becomes available. It is advisory: it does not guarantee internet or API reachability, block requests, or replace retries and HTTP error handling. If connectivity returns while a sync is already in flight, another sync is scheduled after that attempt finishes.

The Android platform channel writes an app-private `AtomicFile` so a completion is durable before sending. The iOS channel uses an atomic protected file in app-private Application Support, excluded from backup. Android backups are disabled. The channels open the system phone app without direct call permission. The Android cache is unencrypted; iOS data protection depends on device configuration. This storage contains customer information and needs a production security review. HTTP cleartext and the hard-coded token are also mock-only.

## Step 2: findings and verification

The user ran the opt-in host-side client tests against separately started fresh mock servers. In calm mode, the selected test passed for the 60-record paginated list, detail, cash completion and duplicate-tap guard. In `--real` mode, the selected test passed for the list and detail, simulated offline completion and restart, recovery, two 503 responses, the 429 retry delay and a delayed response retried with the same key. Each run skipped the test for the other mode. The servers were stopped afterward.

These tests exercise the actual `CourierApi` and `CourierController`, but simulate offline transport and reuse an in-memory test store across controller restarts. They do not establish that native storage survives a process restart, that a real network interruption recovers, or that the device UI and dialer work. The user also reports 21 passing fake-based tests, clean Flutter analysis, a successful Android debug build, and an iOS simulator launch without the earlier storage error; the iOS launch had no API connection.

On 20 December 2026, an Android emulator refreshed against the real-mode mock and displayed 60 stops. Detail showed an address and notes, and the customer action opened the Android dialer with a populated number; no call was placed. A paid delivery showed £0 due and completed. A cash delivery rejected £293.24 when £293.25 was due, then accepted £293.25. The mock confirmed both deliveries as delivered. That initial check did not exercise network loss or a process restart.

A later Android emulator check used a separate test package against the real-mode mock. With Wi-Fi and mobile data disabled, a paid completion stayed pending and the server still showed it assigned. After a force-stop and cold start, the cached list and pending completion survived. Restoring the original network settings and manually syncing marked it delivered on the mock. This demonstrates one paid-delivery recovery across an actual process restart; it does not establish behavior for all network conditions, devices or iOS.

Static inspection of the `--real` server also found:

- Some amounts are decimal strings, some phone numbers are null, some timestamps lack offsets, and records include other dates, `failed`, and deliveries assigned to another courier. List records do not reveal the assignee.
- Detail for ID 12 can be delayed; ID 7 can return two 503s; ID 20 can return 429 with `Retry-After: 3`; and reassigned IDs can return 409.
- For ID 33, the server changes state and saves the successful idempotency result before delaying the response. A client timeout therefore does not imply failure; the same key must be reused.
- The server keeps delivery state and idempotency results only in memory and loses them on restart. Its implementation retains keys until restart; the API notes instead describe a 24-hour lifetime.

Still needed: expand device recovery coverage for other failures. Do not restart the mock during recovery exercises because it loses state and idempotency keys. Check iOS against a suitable HTTPS endpoint and test calling on a physical phone if required.

An offline Android debug build with detailed warnings succeeded. The warnings include Flutter-template compatibility flags for AGP's old DSL and Kotlin integration, deprecated APIs and Kotlin warnings in Flutter's Gradle plugin, and an Android SDK XML tools version mismatch. The flags and toolchain should be migrated together with a compatible Flutter/AGP version; removing them without that verification could break the build.

## Omissions and questions

- There is no route map, new-assignment notification, or background worker. The iOS runner launched after the platform-channel fix; the channel’s persistence across a restart has not been tested. Sync resumes while the app is open or returns to foreground. What delivery latency is acceptable while the app is closed?
- The mock offers no customer-not-home endpoint or office number; the UI asks the courier to call the office. What outcomes and contact details should be supported?
- How should the API identify the current courier, filter assigned jobs, define London business days and normalize timestamps? It currently cannot support a trustworthy today-only view when phones have wrong clocks.
- What server reconciliation API or operational procedure confirms a timed-out completion after key expiry, a 409, or a server restart? How should cash discrepancies be resolved?
- What retention, encryption, authenticated access, lost-device revocation and data deletion policy is required? How should the app preserve unsynced work during account removal or a device change?
- The completion timestamp comes from the phone and may be wrong. Can the platform accept an uncertain device timestamp and distinguish it from receipt time?
