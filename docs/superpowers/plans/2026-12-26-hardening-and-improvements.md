# Hardening & Improvements Plan (after v1.6.0)

> **Goal:** Close every open issue from the v1.6.0 review and make remote parenting dependable: what a parent sets on their phone happens on the kid's phone, and what the kid watches shows up on the parent's phone.

Already fixed in v1.6.0 and not repeated here: pairing expiry, remote pause during playback, time-limit bypasses, account listing, Shorts audio, icon menu.

**Order:** Release 1 is safety, Release 2 is the parent experience, Release 3 is maintenance. Each ships alone. The backend always deploys before the app, and stays compatible with v1.6.0 phones.

---

## Evidence (checked 2026-12-26)

| Finding | Evidence |
|---|---|
| Live Studio PIN is still `1234` | `admin_settings.parent_pin` in production D1 |
| PINs are stored as plain text on the server | `families.parent_pin`, `admin_settings.parent_pin`; `pin.ts`, `login.ts` |
| Rate limits live in Worker memory, so they reset and aren't shared between instances | `src/lib/rateLimit.ts` |
| The multiplication question opens the parent area even when a PIN is set; wrong answers are unlimited | `parent_gate_dialog.dart` `_verify()` |
| A parent who forgets their password is locked out | No reset flow in `auth.ts`; route not in the allowlist in `[...all].ts` |
| **Kids' watch time never reaches the parent's phone** | Upload runs only from a button on the kid's device; `parent_analytics_screen.dart` reads the local database; production has 0 `watch_events` |
| Setting changes are lost when the parent is offline | 9 `unawaited(_api...)` calls in `app_provider.dart`, results ignored |
| The time limit counts time since the app opened | `isAutoplaySessionLimitReached` uses `_sessionStartTime`; killing the app resets it |
| The time limit does nothing when autoplay is off | Same getter returns false when `!_autoplayEnabled` |
| Failed watch batches are still reported as saved | `db.batch(...).catch(log)` in `metrics/watch.ts` |
| An unpaired kid phone falls back to the shared public library | `syncFromCloud()` -> `syncCatalog()` -> `default_family` |
| Old rows are never cleaned up | 65 expired pairing rows, 8 expired sessions, no scheduled job |
| 39 dependency advisories (1 critical, 15 high) | `pnpm audit --prod`; the critical one is Vite's dev server, not the live site |
| Media server is unreachable | `https://kidsapi.waqas.pro/health` returns 521 |
| Release APKs use this Mac's debug key | `android/app/build.gradle` |
| No automated checks on push | No `.github/workflows` |

---

## Release 1 — v1.6.1: Safety

### 1.1 Server PIN (`apps/portal`)
- Store PINs as salted PBKDF2 hashes. Migration `0012` adds `pin_hash` and `pin_salt` to `families`; an existing plain-text PIN is hashed at its next successful login, then blanked.
- PIN login refuses the default `1234`. **Blocked until the owner has set a new PIN**, otherwise they are locked out.
- **Test:** old PIN logs in once and is upgraded; plain text is gone; `1234` is rejected.

### 1.2 Durable rate limits (`apps/portal`)
- Migration `0013` adds a `rate_limits` table (bucket + IP, count, reset time), used for PIN login, account login, sign-up and pairing. Status polling keeps the in-memory limiter to avoid extra writes.
- PIN login also locks for 15 minutes after 10 failures.
- **Test:** the limit holds after the in-memory state is cleared.

### 1.3 Parent gate (`apps/mobile`)
- PIN set: only the PIN works. Default PIN: the question still works and forces a PIN change, as today.
- 5 wrong tries locks the gate for 1 minute, doubling up to 15; stored so a restart doesn't clear it.
- "Forgot PIN" for paired devices: the parent resets it from their own phone (`family_settings.pin_reset_at`, applied at the next sync).
- **Test:** correct product with a custom PIN is refused; lock survives a restart.

### 1.4 Real screen-time limit (`apps/mobile`)
- Count seconds actually watched today, from the watch log already in SQLite plus the current video. Survives restarts and resets at midnight.
- Applies whether autoplay is on or off, and also mid-video with a one-minute warning.
- "Continue" lets the grown-up add 15, 30 or 60 minutes.
- Embedded videos count only while playing (use the state events `kid_embed_player.dart` already receives).
- **Test:** restart, pause, midnight, autoplay off, extra time.

### 1.5 Unpaired phones (`apps/mobile`)
- After a remote unpair, show the pairing screen and keep the existing library instead of silently loading the shared one. A parent can choose standalone mode behind the gate.

### 1.6 Signing key
- Create a proper release key, kept outside git, with `key.properties` read by `build.gradle`.
- **Constraint:** Android rejects updates signed with a different key. Use APK key rotation (`apksigner --lineage`), which works on Android 9 and later. Test an update from v1.6.0 on a real phone before publishing. Until then, keep the current key and back it up.

---

## Release 2 — v1.7.0: Remote parenting that works

### 2.1 Kids' watch time on the parent's phone
- **App (kid):** upload the watch log automatically every 5 minutes, on app resume, and when a video closes. Reuse `syncWatchEventsToServer()`.
- **Backend:** report a batch as saved only if D1 saved it; ignore duplicate events when counting views; add `GET /api/v1/parent/analytics` on top of the existing `AnalyticsService`.
- **App (parent):** in parent mode the analytics screen reads that endpoint, with filters by child and device.
- **Test:** a failed D1 batch is retried; a repeated batch doesn't double-count.

### 2.2 Offline-safe changes
- New `pending_changes` SQLite table. Every remote change (settings, add, delete, pause) goes through one queue that retries with backoff and keeps only the latest value per setting.
- Show "Saved", "Waiting for connection" or "Failed, tap to retry". Pause must never look active until the server confirms.
- An expired login shows "Sign in again" instead of failing silently.
- **Test:** change offline, reconnect, confirm it arrives once and in order.

### 2.3 Device status
- Record `last_seen_at` and `app_version` on sync (written at most every 5 minutes) and show them per device: "Active now", "Last seen 2 h ago", "Paused".

### 2.4 Faster pause
- Poll every 15 seconds while a video is playing, 60 seconds otherwise. Unchanged polls stay small.
- Instant push (Firebase or Durable Objects) is deferred until 15 seconds proves too slow.

### 2.5 Account basics
- Password reset by email, change password, and delete account with all family data.
- **Needs an email sender** (see decisions).

### 2.6 Per-child rules
- Move limits and pause from the family to each child, with the family value as default. Add a bedtime window (for example 20:00 to 07:00).
- Old apps keep receiving the family-level values.

---

## Release 3 — v1.7.1: Maintenance

- **3.1 Checks on every push:** GitHub Actions for analyze, tests, typecheck, build and the multi-tenant test. Add `tsx` as a dev dependency and a `pnpm test` script; today the test needs a manual download.
- **3.2 Dependencies:** update Astro (>= 7.4.5), Vite (>= 8.3.7), better-auth (>= 1.7.16), and transitive `undici`, `sharp`, `ws`. Re-check that the Worker starts: a better-auth dependency broke it once before.
- **3.3 Cleanup job:** daily Cloudflare Cron Trigger removing expired pairing rows, sessions and rate limits, and watch events older than 12 months.
- **3.4 Media server:** it is offline, so stop building video links to it when it isn't configured. Remove the hardcoded `kidsapi.waqas.pro` in `thumbs/[...key].ts`.
- **3.5 Release script:** upload APKs before pushing `version.json`, so nobody is offered an update that isn't downloadable yet.
- **3.6 Split `app_provider.dart`** (about 1,900 lines) into catalog, parental controls, cloud sync and account parts. No behaviour change, one part per commit.
- **3.7 Remove unused code:** `player_control_drawer.dart`. `apps/mobile-android` has not changed since 2026-10-09; archive only if the owner agrees.
- **3.8 Error reporting:** sample Worker logs in Cloudflare; app crash reports only with parent opt-in, and never any child data.

---

## Decisions for the owner

| # | Question | Default if you say "go" |
|---|---|---|
| 1 | New Studio PIN | **No default. You must set it**; blocks only the `1234` refusal in 1.1 |
| 2 | Require the PIN once one is set? | Yes |
| 3 | Which email service sends password resets? | Resend; needs your account and a verified domain. 2.5 waits, the rest continues |
| 4 | Keep the media server? | No, Cloudflare and YouTube playback only |
| 5 | Archive the old native Android app? | Leave it untouched |

## Definition of done, per release
1. New behaviour has a test that fails without the change; the full app and portal suites pass.
2. Migrations only add columns or tables, and are applied before the Worker deploys.
3. A v1.6.0 phone still syncs with the new backend.
4. Checked on two real phones: pair, pause mid-video, reach the limit, remove videos, go offline and back.
5. The APK installs over the previous version.

## Not included
Next.js rewrite, iOS release, and Play Store listing. Play Store needs its own review of YouTube's terms and children's privacy rules.
