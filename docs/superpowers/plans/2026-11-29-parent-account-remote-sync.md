# Parent Account, Multi-Tenant Backend & Phone-to-Phone Remote Sync Plan

> **Goal:** Allow parents to create their own account, sign in from **their own phone** (via the MyKidsTube app in Parent Mode or mobile-friendly web Studio), pair their children's devices, and remotely manage videos, categories, child profiles, screen-time limits, and locks — without ever touching the child's phone.

---

## 1. Architecture Decision: Keep Existing Astro (`apps/portal`) vs New Next.js Project?

**Verdict: Keep & extend `apps/portal` (Astro + React + Better-Auth + Drizzle ORM + Cloudflare D1/R2) — do NOT build a separate Next.js project.**

Why:
1. **Your backend stack already exists in `apps/portal`:**
   - **Better-Auth** is already wired with `bearer()` tokens (for mobile apps), cookies, and passkeys (`apps/portal/src/lib/auth.ts`).
   - **Drizzle ORM + Cloudflare D1** already defines `user`, `session`, `families`, `child_profiles`, `devices`, `videos`, `categories`, and `watch_events` (`apps/portal/src/db/schema/`).
   - **Device pairing + YouTube metadata + R2 asset storage** are already running on Cloudflare Workers ($0/month free tier).
2. **Phone-to-Phone Sync does not benefit from Next.js SSR:**
   - A Next.js project would duplicate API routes, auth, and database schemas while forcing you to host/maintain two web backends.
   - Instead, **one unified API** in `apps/portal` serves both:
     - **Flutter App (Parent Mode)** on the parent's phone (using Bearer token auth), AND
     - **Astro `/studio` (Mobile-Responsive PWA)** as a zero-install web fallback on any phone/desktop browser.

### Recommended Stack ("Best Stack")
- **Backend & Sync API:** Existing `apps/portal` (Astro API routes + Drizzle ORM + Cloudflare D1 + Better-Auth Bearer/Cookie auth).
- **Parent Phone Client:** Add a **"Sign in as Parent"** flow inside `apps/mobile` (Flutter) reusing `ParentDashboardScreen` backed by cloud sync APIs.
- **Kid Phone Client:** Existing `apps/mobile` in **Paired Kid Mode** (authenticates via device Bearer token and syncs catalog + remote parental rules).
- **Near-Real-Time Sync Transport:** Fast version-hash polling (`GET /api/v1/sync` with `If-None-Match` / `catalog_version`) on app foreground, periodic timer (e.g., every 60s when unlocked/active), and manual refresh — with optional future upgrade to Cloudflare Durable Objects / FCM push if instant sub-second lock commands are desired.

---

## 2. Current Gaps in the Codebase

1. **Public Account Sign-Up Is Disabled:**
   - `apps/portal/src/lib/auth.ts` sets `disableSignUp: true` and defaults users to `role: 'unapproved'`.
2. **No Multi-Tenant Family Scoping (`family_id`):**
   - `apps/portal/src/db/schema/catalog.ts` (`videos`, `categories`) has no `family_id` column.
   - `apps/portal/src/pages/api/v1/devices/pair.ts` hardcodes `family_id = 'default_family'`.
   - `CatalogRepository.getVideosByProfile` (`apps/portal/src/features/catalog/catalog.repository.ts`) and `/api/studio/devices` return global rows without filtering by `family_id`.
3. **No Remote Parental Settings Sync:**
   - Screen-time limits, autoplay, intro-skip duration, bedtime/remote pause, and parent PIN only live locally on the kid's device in SQLite (`apps/mobile/lib/services/database_service.dart`).
4. **No Parent Login Mode in Flutter (`apps/mobile`):**
   - `apps/mobile` only supports local standalone mode or kid-device pairing (`DevicePairingScreen`), not signing into a parent Better-Auth account from a separate parent phone.

---

## 3. Execution Plan (Phased Implementation)

### Phase 1: Multi-Tenant D1 Schema & Family Provisioning (`apps/portal`)
**Files:**
- `apps/portal/src/db/schema/profiles.ts`, `catalog.ts`, `devices.ts`
- `apps/portal/migrations/0009_multi_tenant_family_sync.sql`
- `apps/portal/src/lib/auth.ts`, `apps/portal/src/lib/familyContext.ts` (new helper)

**Tasks:**
- [x] Add `owner_user_id` to `families` (1 user -> 1 family workspace; automatically created on first sign-up or login).
- [x] Add `family_id` to `videos`, `categories`, and a new `family_settings` table (`family_id`, `daily_limit_minutes`, `autoplay_enabled`, `skip_intro_long`, `skip_intro_shorts`, `skip_intro_seconds`, `remote_paused`, `parent_pin_hash`, `sync_version`, `updated_at`).
- [x] Update `apps/portal/src/lib/auth.ts`:
  - Enable email/password sign-up (`disableSignUp: false`) with automatic `role: 'parent'` and automatic `families` + default `child_profiles` + `family_settings` creation via Better-Auth `databaseHooks.user.create.after`.
- [x] Create `resolveAuthContext(context)` helper returning `{ kind: 'parent' | 'device', userId, familyId, profileId?, deviceId? }`. Reject any request without a valid parent session or paired device token.

### Phase 2: Family-Scoped APIs & Delta Sync Endpoint (`apps/portal`)
**Files:**
- `apps/portal/src/features/catalog/catalog.repository.ts`
- `apps/portal/src/pages/api/v1/sync.ts` (new unified kid sync endpoint)
- `apps/portal/src/pages/api/v1/parent/*` (parent mobile endpoints)
- `apps/portal/src/pages/api/v1/devices/pair.ts`, `register.ts`, `status/[code].ts`
- `apps/portal/src/pages/api/studio/*.ts`

**Tasks:**
- [x] Scope **all** queries & mutations in `CatalogRepository`, `/api/v1/catalog`, `/api/v1/profiles`, `/api/v1/ingest`, `/api/studio/videos`, `/api/studio/devices`, `/api/studio/analytics` by `auth.familyId`.
- [x] Update `/api/v1/devices/pair.ts`: bind `family_id` from the authenticated parent (`auth.familyId`), instead of `'default_family'`, and validate that `profile_id` belongs to `auth.familyId`.
- [x] Add `GET /api/v1/sync` (Device-authenticated):
  - Accepts `?since_version=<int>` and returns `304` / `{ unchanged: true }` if `family_settings.sync_version` matches.
  - Otherwise returns `{ sync_version, profiles, categories, videos, settings, device_status }` scoped strictly to that device's `family_id` & `profile_id` (plus `remote_paused` flag).
- [x] Add Parent Remote Control endpoints (`requireAuthenticatedParent`):
  - `GET/PUT /api/v1/parent/settings` — read/update screen-time limit, autoplay, intro skip, remote pause/lock, and increment `sync_version`.
  - `POST /api/v1/parent/profiles` — create/edit/delete child profiles for the parent's family.
  - `POST /api/v1/parent/videos/batch` & `DELETE /api/v1/parent/videos` — add/assign/remove videos per child profile and increment `sync_version`.

### Phase 3: Flutter Parent Mode & Remote Sync (`apps/mobile`)
**Files:**
- `apps/mobile/lib/screens/parent_account_auth_screen.dart` (new: Sign Up / Sign In with email + password)
- `apps/mobile/lib/screens/device_pairing_screen.dart` (add "I'm a Parent (Manage Kids)" entry point alongside "Pair Kid's Device")
- `apps/mobile/lib/services/vps_api_service.dart` (add auth login/signup via `/api/auth/sign-in/email`, `/api/auth/sign-up/email` with Bearer token, plus `/api/v1/sync`, `/api/v1/parent/*`)
- `apps/mobile/lib/providers/app_provider.dart` (add `AccountMode`: `standalone | kidPaired | parentRemote`)

**Tasks:**
- [x] Add **Account Role Selector** during setup / Settings:
  - **Parent's Phone (`parentRemote` mode):** Sign up or sign in with Better-Auth email/password -> saves Bearer token in `FlutterSecureStorage` -> loads `ParentDashboardScreen` directly without kid video feed. Every add/delete/settings/pair action pushes straight to `apps/portal` and bumps `sync_version`.
  - **Kid's Phone (`kidPaired` mode):** Displays 6-digit pairing code -> parent types the code on *their* phone inside Parent Dashboard -> kid's phone receives device Bearer token -> background/foreground `syncFromCloud()` pulls family-scoped videos, profiles, remote pause status, and parental rules (screen time, intro skip, autoplay).
- [x] Enforce remote settings on Kid's device: when `remote_paused == true`, show a calm "Paused by Parent" lock overlay until unpaused remotely.

### Phase 4: Responsive Mobile Polish on Astro Studio (`apps/portal`)
**Files:**
- `apps/portal/src/components/LoginPage.tsx` (enable Sign Up tab alongside Sign In)
- `apps/portal/src/components/StudioDashboard.tsx` (mobile bottom nav / drawer polish)

**Tasks:**
- [x] Add Sign Up form on `/login` so parents can create accounts from a web browser as well.
- [x] Ensure `/studio` device pairing, profile management, and remote settings cards work smoothly on 375px mobile viewports.

### Phase 5: Verification & Tests
- [x] `apps/portal`: Unit/integration tests for cross-family isolation (Family A cannot read/delete Family B videos or pair Family B devices) and `sync_version` bump behavior.
- [x] `apps/mobile`: Tests for `AccountMode` state transitions, parent auth Bearer injection, and `syncFromCloud()` applying remote settings (screen-time limit, intro skip, remote pause) cleanly.
