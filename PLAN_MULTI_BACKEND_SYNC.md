# Account & Sync — Unified Multi-Backend Design (Migration-Safe)

## 0. Problem & Goals

Two independent sync engines exist today:

| | Our Cloud (`PocketBaseSyncService`) | External (`CloudSyncController`) |
|---|---|---|
| Identity | 1 PB user account (`users` collection) | No account; WebDAV creds or GitHub token |
| Data model | Per-record rows scoped by `user` + `profile_index` (`profiles`, `profile_settings`, `watch_progress`, `custom_lists`, `profile_stats`, `user_devices`) | One flat snapshot: WebDAV `AnymeX/anymex_cloud_sync.json.gz` (gzip JSON), Gist `anymex_progress.json` (v1 flat progress / v2 structured) |
| Conflict strategy | `updated_at` delta + outbox timestamps + tombstones + realtime | Full-state snapshot + ETag probe + canonical section hash + additive `_mergeRemoteIntoLocal` |
| Profile scope | Multi-profile (up to `kMaxProfiles`) | Single profile (no `profile_index` anywhere) |
| Triggers | `init()`, `KvHelper.onChanged`, realtime, sign-in | launch timer (3s), lifecycle exit, player/reader `scheduleAutoSync()` |

**Goal:** Let users pick Our Cloud **or** External storage (WebDAV / GitHub Gist) from one "Account & Sync" experience, with full multi-profile parity on both, **without breaking or discarding existing synced data** on either backend.

**Non-goals:** No A→B wire-format translator. No auto-switching. No deletion of old WebDAV "Cloud Sync" settings route (`settings_cloud_sync.dart`, registry `cloud_sync`, `settings_labels.dart` stay intact).

## 1. Core Principles ("the better way")

1. **Local Isar is the only pivot.** Both engines already have `Isar ↔ own format` adapters (`_buildLocalPayload`/`_mergeRemoteIntoLocal` and `enqueueAllLocalDataForProfile`/`_applyRemote*`). Handoff never converts files directly; it goes `Backend A → Local Isar → Backend B` with an explicit user-chosen direction.
2. **Additive schema evolution, zero data loss.** Existing WebDAV `anymex_cloud_sync.json.gz` becomes **profile 1** unchanged; new profiles get sibling files. Existing Gist v1/v2 JSON stays readable and becomes `profileData["1"]` in an additive v3 envelope. No existing file is renamed, deleted, or rewritten into an incompatible shape.
3. **Never auto-run both.** A single `SyncCoordinator` owns the active backend. Only one engine may write to Isar at any moment; switching always stops the previous engine first.
4. **Preserve saved credentials.** `CloudSyncController.disconnect()` currently deletes WebDAV credentials and the Gist token — add `deactivate()` (timers + `_activeProvider` + `isConnected` only) and use it on backend switch so switching back never asks for secrets again.
5. **Backup before handoff.** `PocketBaseSyncService.exportBackupJson()` is written to a timestamped local file before any direction-dependent switch; user can share/download it.
6. **Explicit direction on first switch.** Never guess "local wins" or "remote wins" when both sides have data. Offer `Keep local (upload)`, `Use remote (merge into local)`, or `Cancel`.
7. **Keep all UI AnymeX + l10n** and all errors typed via `SyncError`; no raw `e.toString()`, no generic "Failed", no comments in new AnymeX code.

## 2. Target Architecture

### 2.1 `SyncCoordinator` (new — `lib/controllers/sync/sync_coordinator.dart`)

```dart
enum SyncBackend { none, ourCloud, external }
enum SyncHandoffDirection { keepLocal, useRemote, cancel }
```

- `GetxController`, registered `permanent` in `lib/main.dart` **before** `PocketBaseSyncService.init()` and `_initializeGetxController()`.
- Rx state: `backendRx`, `externalProviderRx` (`webdav`/`gist`), `busyRx`, `lastErrorRx`, `profileCountRx`, `lastSyncAtRx`.
- Persisted key: `SyncKeys.activeBackend` in `lib/database/data_keys/keys.dart`.
- `Future<void> init()`:
  - Resolve target in order: saved `SyncKeys.activeBackend` → if unset, infer from existing state (`PocketBaseSyncService.isSignedIn` → `ourCloud`; else `CloudSyncKeys.provider` non-empty with valid creds → `external`; else `none`).
  - **Do not** overwrite legacy keys. First launch after upgrade with existing WebDAV/Gist or PB state resolves automatically with zero user action and zero data loss.
  - Initialize only the active engine.
- `Future<SyncError?> switchTo(SyncBackend target, {required SyncHandoffDirection direction})` — §4.
- `Future<void> onProfileSwitched(int profileId)` — rebind active engine (§3.4).
- `Future<void> syncNow({bool userInitiated = true})` / `scheduleAutoSync()` — single dispatcher.

### 2.2 Mutual-exclusion gate points

| File | Change |
|---|---|
| `lib/main.dart:228` | Replace direct `PocketBaseSyncService.init()` with `SyncCoordinator.init()`. Register `SyncCoordinator` permanent before controllers. |
| `lib/services/pocketbase_sync_service.dart` | `KvHelper.onChanged` hook, `syncNow()`, `_ensureRealtimeSubscribed()`, `_scheduleRetry()`, `enqueue*` guard on `SyncCoordinator.isOurCloudActive`. `signIn()` / `signInWithToken()` first call `SyncCoordinator.activateOurCloud()` (which calls external `deactivate()`). `signOut()` does **not** delete external config. Add lazy enqueue of other profiles' data on profile switch. |
| `lib/controllers/sync/cloud/cloud_sync_controller.dart` | `onInit()` launch timer, `didChangeAppLifecycleState`, `scheduleAutoSync()`, `syncNow()` guard on `SyncCoordinator.isExternalActive`. `connectGist()` / `saveWebDavConfig()` call `SyncCoordinator.activateExternal()` (which calls `PocketBaseSyncService.signOut()` — safe, preserves PB server rows). Add `deactivate()` that keeps credentials. |
| `lib/screens/anime/watch/controller/player_controller.dart:4154`, `lib/screens/manga/controller/reader_controller.dart:937`, `lib/screens/novel/reader/controller/reader_controller.dart:967` | Replace direct `cloudSync.scheduleAutoSync()` with `SyncCoordinator.scheduleAutoSync()`. |
| `lib/services/profile_service.dart:224,269,336` | Enqueue calls already gated by `isSignedIn`, which is false in external mode; add explicit coordinator check for clarity. |

## 3. External Multi-Profile Design (the missing piece)

Local storage is **already partitioned per profile**: `ProfileService.databaseNameForProfile(id)` → `AnymeX.isar` (profile 1), `AnymeX_profile_2.isar`, etc., and `switchAppProfile()` closes/reopens `isar`. External can mirror this directly.

### 3.1 Profile manifest (shared contract)

New `lib/controllers/sync/cloud/external_profile_manifest.dart`:

```dart
class ExternalProfileManifest {
  int activeProfileId;
  List<UserProfile> profiles;   // id, name, avatarColorHex, avatarUrl, optional pin salts/hashes
}
```

- `load()` / `save()` implemented per provider (§3.2, §3.3).
- If no manifest exists on remote: reconstruct from local `ProfileService.profiles` and write it (for Gist, legacy data belongs to profile 1). This is how existing single-profile users upgrade seamlessly.
- **PIN policy:** `pinSalt`/`pinHash` are **local-only by default**; include in manifest only when `profile.syncSecretsEnabled` is true. Never sync WebDAV/Gist credentials or PB tokens.

### 3.2 WebDAV — per-profile files

In `lib/controllers/sync/cloud/webdav_provider.dart`:
- Add `final String remoteFileName;` (default `WebDavProvider.syncFileName = 'anymex_cloud_sync.json.gz'`), use it in `uploadData()`, `downloadData()`, `getMetadata()`, `deleteFile()`.
- Add `uploadManifest(Map)` / `downloadManifest()` using plain JSON `anymex_profiles.json` in the same `subDirectory` (`AnymeX`), reusing `_ensureDirectory()` and `_buildUri()`.
- File naming:
  - profile 1 → `anymex_cloud_sync.json.gz` (**exact legacy filename** — old users' data reads immediately)
  - profile N>1 → `anymex_cloud_sync_profile_$N.json.gz`
- `CloudSyncController._rebuildProvider()` constructs `WebDavProvider(..., remoteFileName: SyncCoordinator.remoteFileNameForProfile(ProfileService.activeProfileId))`.

### 3.3 GitHub Gist — additive v3 envelope

`GistSyncService` uses one gist file `anymex_progress.json`. Multiple gists would fragment user data, so v3 is an additive envelope in the same file:

```json
{
  "schemaVersion": 3,
  "lastUpdated": 1234567890,
  "activeProfileId": 1,
  "profiles": [ {"id": 1, "name": "...", "avatarColorHex": "...", "avatarUrl": null} ],
  "profileData": {
    "1": { "library": {...}, "settings": [...], "sourceMappings": [...], "stats": {...}, "progress": {...} },
    "2": { ... }
  },
  "progress": { ... }
}
```

In `lib/controllers/sync/cloud/gist_cloud_sync_provider.dart`:
- `downloadData()`: read `profileData["<activeProfileId>"]` when `schemaVersion >= 3`; fall back to existing v2 (`library`/`settings`/`stats`/`progress`) or v1 (flat progress) mapped to profile `"1"` — **existing Gist users lose nothing**.
- `uploadData()`: merge into `profileData["<activeProfileId>"]`, preserve all other `profileData` entries, `profiles`, and legacy `progress` mirror; never drop unknown keys.
- `downloadManifest()` / `uploadManifest()` operate on `profiles` + `activeProfileId`.
- `GistCloudSyncProvider.getMetadata()` continues to use `_service.getMetadata()` (ETag) so `_hashPayload` short-circuit still works; include `sectionsSig + profileId` in `lastRemoteVersion` so switching profiles cannot falsely skip sync.

### 3.4 Profile-switch rebinding

`lib/main.dart:switchAppProfile()` after `Database().switchProfile(targetProfileId)`:
- Call `SyncCoordinator.onProfileSwitched(targetProfileId)`.
- External active: rebuild provider with new profile's filename/namespace, reload `CloudSyncController` preferences + status for that profile, clear `CloudSyncKeys.lastPayloadHash`/`lastRemoteVersion` (they are profile-specific), and run `syncNow(userInitiated: false)`.
- Our Cloud active: `PocketBaseSyncService` filters by `ProfileService.activeProfileId`; refresh status/toggles and enqueue that profile's local data if not yet uploaded.

### 3.5 Secret-key parity

Unify exclusion policy between `SyncConflictResolver.isSecretSettingKey` / `isDeviceLocalSettingKey` (`lib/services/pocketbase_sync_service.dart`) and `CloudSyncController._excludedSyncSettingKeys` + `_buildLocalPayload()` filters: one shared helper so credentials/tokens/device-local keys never cross backends.

## 4. Safe Handoff / Migration Flows (existing users)

All flows run through `SyncCoordinator.switchTo()`, inside `AnymeXDialog` + `AnymeXProgressIndicator`, with `exportBackupJson()` first.

### 4.1 Existing External user → add Our Cloud
1. Nothing changes on their WebDAV/Gist files until they explicitly sign in to Our Cloud.
2. `PocketBaseSyncService.signIn()` already calls `_enqueueAllLocalProfiles()` + `enqueueAllLocalDataForProfile(activeProfileId)` and pulls full remote history (`lastSyncAtRx == null` → no `updated_at` filter). That's an additive merge, not an overwrite.
3. For remaining profiles, enqueue their local data lazily on `onProfileSwitched` (or via a controlled `Database().switchProfile()` loop with progress) so all profiles reach Our Cloud.
4. `backendRx = ourCloud`; external credentials stay saved for instant switch-back.

### 4.2 Existing Our Cloud user → add External
1. `PocketBaseSyncService.signOut()` clears local auth only; PB server rows remain untouched.
2. Configure WebDAV/Gist (existing `SettingsCloudSync` / new External tab).
3. Direction choice: **Upload local → External** (default) or **Merge remote → Local**.
4. Load/create manifest; for each local profile, produce its snapshot via `CloudSyncController._buildLocalPayload()` on that profile's Isar DB (controlled `Database().switchProfile()` loop, restoring original profile at the end) and upload to that profile's file/namespace.
5. Clear `CloudSyncKeys.lastPayloadHash` / `lastRemoteVersion`; set `backendRx = external`.

### 4.3 Both sides already have divergent data
- Never auto-merge. Show last sync time, profile count, and pending count for both.
- Per-profile direction (`Keep local` / `Use remote` / `Merge`), using existing `_mergeRemoteIntoLocal()` for external and timestamp-based `_applyRemote*` for PB.
- Cancel at any point leaves the previous backend active (all writes stop before any transfer begins).

### 4.4 Switching back (A → B → A)
- Clear stale sync metadata: `CloudSyncKeys.lastPayloadHash`, `lastRemoteVersion`, PB `lastSyncAtRx`, `pendingSettings`.
- PB sign-in pulls full remote history (null `lastSyncAtRx`) → reconciles deleted/renamed profiles; external WebDAV re-reads its existing files, Gist re-reads v3 `profileData`.
- No credentials need re-entry (`deactivate()` preserved them).

## 5. UI Design (AnymeX components + l10n only)

- `lib/screens/profile/profile_sync_page.dart`:
  - `AnymeXPills` backend selector at top: **Our Cloud** / **External Storage**; header via `AnymeXScaffold(showHeader: true, headerTitle: ...)` + `AnymeXHeaderScope`.
  - Our Cloud view: current sign-in/sign-up/account UI unchanged (already fixed password `showObscureToggle`), plus "Use external storage" action.
  - External view: provider pills (WebDAV / GitHub Gist), reuse config forms extracted from `settings_cloud_sync.dart` (`_buildWebDavConfig`, `_buildGistConfig`), `AnymeXButton` Connect / Sync now / Test connection, profile count + last sync status, "Switch to Our Cloud" action.
  - Handoff confirmation: `AnymeXDialog` + direction `AnymeXPills` + `AnymeXProgressIndicator`; `errorSnackBar` / `successSnackBar`.
- `lib/screens/settings/settings.dart`: "Account & Sync" subtitle = `Our Cloud · <displayName>` / `External · WebDAV/Gist (N profiles)` / `Not configured`.
- `lib/screens/settings/registry/settings_registry.dart` + `settings_labels.dart`: keep `cloud_sync` entry and old "Cloud Sync" screen untouched; optionally point its description at External storage.
- `lib/screens/settings/sub_settings/settings_cloud_sync.dart`: localize hardcoded English strings if surfaced from Account & Sync; keep AnymeX-only widgets.
- `lib/l10n/app_en.arb`: add `accountSyncBackend*`, `accountSyncExternal*`, `accountSyncHandoff*`, `accountSyncProfileCount` keys; run `flutter gen-l10n`.

## 6. Error Model

Extend `lib/services/sync_error.dart` with `SyncErrorKind` values for external failures: `externalAuthFailed`, `externalUnreachable`, `externalNotFound`, `externalLocked`, `externalQuotaExceeded`, `gistRateLimited`, `handoffCancelled`, `switchInProgress`, `backupFailed`.
- Map WebDAV HTTP (`401/403`, `404`, `423`, `507`, timeout) and Gist `ClientException` to localized messages.
- Replace `CloudSyncController.syncNow()` raw `statusMessage.value = 'Sync error: $e'` and `errorSnackBar('Sync failed: ${e.toString()...}')` with `SyncError.message(context)`.
- No raw `e.toString()` in UI.

## 7. Phasing

| Phase | Scope | User-visible risk |
|---|---|---|
| **0 — Safety guards** | `SyncCoordinator` skeleton, `SyncKeys.activeBackend`, gate all dual-write points, `deactivate()`, `exportBackupJson()` helper | None: behavior identical for existing users |
| **1 — External multi-profile** | Manifest, WebDAV per-profile files, Gist v3 envelope + v1/v2 fallback, `onProfileSwitched` rebinding, secret-key parity | Legacy files remain readable; additive only |
| **2 — Unified UI & handoff** | Account & Sync backend selector + External tab + direction dialog + status/subtitle + l10n | Explicit confirmation before any switch |
| **3 — Errors & verification** | `SyncError` mapping for WebDAV/Gist, full test matrix | None |

## 8. Verification Matrix

- **Legacy upgrade:** existing WebDAV v1 `anymex_cloud_sync.json.gz` and existing Gist v1/v2 JSON read cleanly as profile 1; existing PB account sign-in still merges without loss.
- **Multi-profile external (2 profiles × 2 devices):** create/rename/delete profile, switch profile, verify each WebDAV file / Gist `profileData` entry stays isolated with no cross-profile bleed.
- **Backend switching:** Our Cloud → External → Our Cloud and External → Our Cloud → External, with divergent data, verifying no silent overwrite, no credential loss, no skipped first sync.
- **Concurrency:** player/reader exit hooks + app launch/exit fire only the active backend; `KvHelper.onChanged` produces zero PB outbox entries in external mode.
- **Secrets:** scan both payloads for `AuthKeys_*`, `token`, `auth`, `session`, WebDAV password, Gist token → zero matches.
- **Static checks:** `flutter gen-l10n`, `dart format`, `flutter analyze --no-pub` on all changed files; no added comment lines; no new hardcoded user-facing strings; `settings_cloud_sync.dart` / `cloud_sync` registry unchanged except localized strings.

## 9. Key Files

- New: `lib/controllers/sync/sync_coordinator.dart`, `lib/controllers/sync/cloud/external_profile_manifest.dart`
- Modified: `lib/main.dart`, `lib/database/data_keys/keys.dart`, `lib/services/pocketbase_sync_service.dart`, `lib/services/sync_error.dart`, `lib/services/profile_service.dart`, `lib/controllers/sync/cloud/cloud_sync_controller.dart`, `lib/controllers/sync/cloud/cloud_sync_provider.dart`, `lib/controllers/sync/cloud/webdav_provider.dart`, `lib/controllers/sync/cloud/gist_cloud_sync_provider.dart`, `lib/screens/profile/profile_sync_page.dart`, `lib/screens/settings/settings.dart`, `lib/screens/settings/sub_settings/settings_cloud_sync.dart`, `lib/l10n/app_en.arb`, player/reader controllers (3 hook lines)
- Untouched by design: `lib/screens/settings/registry/settings_registry.dart` (`cloud_sync` id), legacy WebDAV/Gist file formats (readable)
