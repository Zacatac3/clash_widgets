# Remote news, events and game data

See [Publish game data](GAME_CATALOG.md) for the daily version check, equipment, ore, extracted game files, images and scheduled crafted defenses.

For a short schema and publishing reference, see [REMOTE_CONTENT_QUICK_GUIDE.md](REMOTE_CONTENT_QUICK_GUIDE.md).

The app can now read native news articles and event configuration from a public HTTPS folder. The default URL in `clash-widgets-Info.plist` is:

`https://raw.githubusercontent.com/Zacatac3/clash_widgets/main/remote`

## Your initial setup

1. Decide where to host the feeds and game catalog. The default uses this repository's `main` branch. **The repository and branch must be publicly readable without signing in.** If this repository is private, create a separate public content repository, copy `remote/` there, and change `RemoteContentBaseURL` in `clash-widgets-Info.plist` before building. No GitHub token is needed or should be put in the app.
2. Commit and push the implementation and the live files in `remote/` (including the live event definitions). If using another host, publish the three news/event files, `game_manifest.json` and the `game/` folder there. `remote/examples/` is documentation only; the app never reads it.
3. Confirm the base URL plus `/game_manifest.json`, `/latest_event.json`, `/latest_news.json`, and `/news_feed.json` returns raw JSON without authentication. `main` is the configured branch; change the URL if you use a different branch.
4. Run the app on a device or simulator, complete setup, then open **Home → Help (?) → News**. Pull to refresh forces a check, which is useful while testing.
5. Publish a temporary news article with a unique ID, a past UTC `published` date, and `showAsPopup: true`. Restart the app on an already seen version to test the popup. Displaying it marks it seen. With a new app version, What’s New takes priority and news stays unread until the next launch. Verify the image, article, and countdowns on iPhone and iPad.
6. Test a short event against a test village/export before publishing real rules. Check timers, wall costs, widgets after opening the app, and notifications.
7. Ship **one new app build** containing this infrastructure. Older installed builds cannot use it. Subsequent supported content changes require only publishing the JSON/images.

The live event feed contains Hammer Jam for November 1–16, 2026 at 08:00 UTC and an information-only Goblin Workers entry for the full UTC calendar month of November. Existing live news articles are retained independently. Development test content remains in `remote_dev/`, and the example under `remote/examples/` stays disabled. Commit and push feed edits to publish them; local edits alone do not update installed apps.

## Publishing news

News lives in the third tab of the Welcome/What’s New sheet. Home begins with Selected Profile, followed by an Events section only when enabled upcoming/active events exist, then the reorderable cards. Expired and disabled events do not leave an empty section.

- Copy the structure in `remote/examples/news_feed.json`. Put new entries in the live `news_feed.json` while keeping previous entries for the archive.
- Each entry requires a stable unique string `id`, UTC `published`, `showAsPopup`, and `presentation`. `presentation` requires `title`, `summary`, and `sections` (which can be empty). Sections require `title` and `body`; images are optional.
- Set `latest_news.json` to `{ "schemaVersion": 1, "id": "your-new-entry-id" }`. The ID must match the newest article in the feed. Use `null` for an initially empty feed.
- **Publish the feed and images first, then the latest pointer**, preferably in one commit. If publishing isn't atomic, the app rejects a pointer whose entry is absent and keeps its previous cache.
- Give an edited announcement a **new ID** if devices should download the change. The latest pointer is deliberately a cheap ID check; editing an already cached entry under the same ID will not trigger a feed download.
- Only the newest article published by the current date can popup. Older missing articles are downloaded together and appear in the archive. `showAsPopup: false` adds an article without an automatic sheet. Avoid future-dated articles; publish when ready.
- Welcome/What’s New suppresses news popups for the rest of that launch. What’s New checks the app version; a build-number-only change does not reopen it. Closing it does not stack a news modal immediately afterward.
- News read history persists as a set of article IDs for each environment, independently of app versions, builds, and feed refreshes. Opening an article from the archive or displaying its popup marks that ID seen permanently while app data is retained. Older builds’ last-seen marker is preserved. Keep an article’s ID unchanged when editing it; changing the ID makes it new news. Seen articles remain available in the News archive.

## Publishing events

`latest_event.json` contains `{ "schemaVersion": 1, "events": [...] }`. Although its name is singular, it supports multiple simultaneous current/upcoming events, including information-only events with `modifiers: []`.

Copy `remote/examples/hammer_jam.json`, confirm the actual rules, supply a permanent unique ID, replace dates/copy, and set `enabled: true`. Keep event IDs stable across routine text edits; never reuse an ID for next year's event. Set `enabled: false` or remove an event to hide it and stop future modifiers. Already adjusted tracked timers stay adjusted; changes do not undo historical timer effects.

Each event requires `id`, `enabled`, `start`, `end`, `presentation`, and `modifiers`. An optional top-level `icon` uses the image schema below and appears on the left of its Home event card (48 × 48 points). It is separate from `presentation.image`, which is the detail-page artwork. Older feeds can omit `icon`. Advanced rules require event `schemaVersion: 2`; see the [advanced configuration examples](REMOTE_CONTENT_QUICK_GUIDE.md#advanced-event-rules-requires-the-updated-app). Legacy version 1 remains supported. Dates must be UTC in `YYYY-MM-DDTHH:MM:SSZ` format. Before `start` it is upcoming; from `start` up to but excluding `end` it is active; at/after `end` it disappears. This uses the device clock and cached timestamps, without a network request at the boundary. Home and detail countdowns use `xx Days hh:mm:ss` (for example `02 Days 03:04:05`).

Supported modifier fields:

| Field | Meaning |
| --- | --- |
| `categories` | Required array: `builderVillage`, `lab`, `pets`, `builderBase`, `starLab`, or `walls` |
| `timeMultiplier` | Optional duration factor in `(0, 1]`, e.g. `0.5` for half duration |
| `wallCostMultiplier` | Optional wall cost factor in `(0, 1]`; use category `walls` |
| `townHallMin`, `townHallMax` | Optional inclusive Town Hall bounds; defaults to all known Town Halls |
| `dataIDs` | Optional allow-list of exact exported upgrade IDs |
| `excludedDataIDs` | Optional deny-list of exported upgrade IDs |
| `excludeSupercharges` | Optional boolean; set `true` to exclude Supercharge upgrades from that rule |
| `onlySupercharges` | Version 2: only match Supercharge upgrades |
| `superchargeLevels` | Version 2: positive target Supercharge levels, e.g. `[1]` for 0→1 |
| `costMultiplier` | Version 2: resource cost factor, displayed in Supercharge upgrade details |
| `priority` | Version 2: nonnegative rule priority (default 0); highest matching priority per metric wins within an event |

Use separate rules for different Town Hall reductions. **Resource-conditioned Summer Jam rules currently require explicit `dataIDs` for the affected upgrades. There is no automatic resource-name selector.** Use IDs from the bundled mappings and verify against exports. Walls have no single exported upgrade ID, so wall rules should use category and Town Hall bounds only. Seasonal crafted defenses are excluded from timer shortening. Apply any other official exclusions explicitly.

Within an event, the highest matching priority wins separately for each metric; tied rules use the smallest factor. Across events, the smallest factor wins; event reductions do not multiply with each other. Gold Pass and the chosen event factor multiply. Displayed wall costs use `wallCostMultiplier`. Supercharge details in Progress support `costMultiplier`; regular upgrade cost screens, max totals, and ore costs are unaffected.

## Timer behavior and limits

- Imports during an active event receive the discounted full-duration cap at their import timestamp. Already discounted remaining times below that cap stay unchanged; the app never simply halves an exported remaining timer.
- A timer tracked before an active event can be capped at `event.start + baseDuration × Gold Pass at import × event factor`. If its existing end is earlier, keep it. Late launches use the event start timestamp, not the time the app was opened. Existing potion/helper credit is retained for the downstream boost calculations.
- The event multiplier is persisted on each upgrade and used by duration labels and app/widget progress bars, including after the event ends. Applied event IDs are persisted alongside the adjusted end date, so repeated launches cannot halve it repeatedly. Existing saves decode with default values. For legacy upgrades without a stored Gold Pass snapshot, the profile's current selection is used.
- The app does not restore the original duration when the event ends. It ignores events first encountered after they have ended, matching the simplified proposal. **There is no reconstruction of an entirely missed event. Reimport Clash data to correct stale timers in that case.**
- Reconciliation handles all saved villages and persists the result to app-group storage, reloads widgets, and reschedules notifications. The app checks local state while open and on return to the foreground. It does not run a background service: widgets/notifications cannot be guaranteed to reflect a newly started event while the app has never opened since its start. Open the app to sync them.
- Event rules are data, not downloadable code. New mechanics, automatic resource mapping, new calculation categories, new bundled assets, or changes to the native layouts require an app build.

## Images

The event card icon can be configured independently:

```json
{ "icon": { "source": "remote", "value": "https://raw.githubusercontent.com/Zacatac3/clash_widgets/main/remote/images/builder.png" } }
```

The Hammer Jam test uses the existing `remote/images/builder.png`. If its icon cannot load, the card displays a calendar symbol while keeping its title and countdown.

A `presentation` or section can include:

```json
{ "image": { "source": "remote", "value": "https://raw.githubusercontent.com/Zacatac3/clash_widgets/main/remote/images/rewards-v1.png" } }
```

Upload reward graphics to `remote/images/` or another HTTPS host. Use a new filename or URL whenever you replace an image; the app caches by URL. Images are limited to 8 MB and 8192 pixels per dimension, with a disk cache of up to 40 images. Failed or unknown images are omitted while article text remains readable. Full absolute HTTPS URLs let you migrate images to another host later without an app release.

Bundled images use `source: "bundle"` with an image’s asset catalog name. Examples:

- `extras/builder_potion`
- `extras/research_potion`
- `extras/pet_potion`
- `profile/gold_pass`
- `profile/free_pass`
- `changelog/home_example`
- `changelog/progress`
- `changelog/share_progress`
- `changelog/equipment`

Any image already in the installed app’s asset catalog can be referenced by its catalog name (including namespace folders, without a filename extension). No per-image code allow-list is required. The publishing validator discovers image and symbol names from the catalog automatically. Images added to the project after an app was shipped require a new build to become bundled on that device; use a remote image for new artwork without an app update.

## Refreshing and validation

The app renders saved content immediately. Every fresh app process immediately fetches events and the latest-news pointer. Returning to the foreground also fetches on the first open of each local calendar day, or when six hours have elapsed since the last successful refresh. The first daily attempt bypasses a recent failure from the previous day; further failed attempts use the 15-minute retry backoff. The first launch on a new app version or build bypasses the six-hour cooldown and downloads all three files. A build is marked refreshed only after success; a failed attempt retries after the 15-minute backoff. On ordinary same-build checks it downloads the full news feed only if the latest ID is missing locally or there is no initial cache. Failed event fetches retain the last valid event cache and allow a retry after 15 minutes. Every valid event response replaces the entire event list and its persisted cache immediately, including when only one event is removed or the list is empty, even if a separate news request fails. Removed events disappear from Home, lose their active cost modifiers, and any already-open detail page shows “Event ended” instead of continuing its old countdown. Updated or disabled events are resolved from the current feed rather than a captured screen snapshot. Previously adjusted building timers retain their reductions, just as at normal expiry. All admitted refreshes bypass server/CDN caching. Pull to refresh bypasses both intervals. In Settings → Debug, **Grab Remote Files Now** also bypasses both intervals and always downloads all three JSON files, including the full news feed even if its latest ID is already cached. It reports success/failure, shows cache counts and the source URL, and immediately reconciles the refreshed events. New content is not a push notification and is checked on app launch and eligible foreground returns; offline or unopened installations retain their cache. Publish event dates at least a couple of days early.

Run before publishing:

```sh
python3 tools/validate_remote_content.py
```

A GitHub Actions workflow runs the same validation for feed changes. This validates JSON consistency; it does not verify that the game rules or remote image URLs are correct.

Run the shared Swift timer/schema checks from the repository root:

```sh
xcrun swiftc -module-cache-path /tmp/clashboard-swift-module-cache clash_widgets/Models.swift clash_widgets/RemoteContentModels.swift tools/remote_content_tests/main.swift -o /tmp/clashboard-remote-tests
/tmp/clashboard-remote-tests
```

The normal Xcode app build covers the native screens and app/widget model compatibility.

## Current live state

`remote/latest_event.json` enables Hammer Jam from `2026-11-01T08:00:00Z` until `2026-11-16T08:00:00Z`, with a 0.5 time multiplier for eligible Home Village builder, Laboratory, and Pet House upgrades and a 0.5 wall cost multiplier. Temporary Supercharges and seasonal Crafted Defenses are excluded. The event details describe the 50% upgrade cost reduction and doubled resource production and collector storage; the engine only calculates timer and wall cost reductions. A separate information-only Goblin Workers entry runs for the full UTC calendar month of November (November 1 at 00:00 UTC until December 1 at 00:00 UTC). The live news archive and development fixtures are unchanged; see `remote_dev/` for test content. Commit and push these feed changes to publish them.

## Five-minute lifecycle test (no publishing required)

Use **Settings → Debug → Event Testing → Start 5-Minute Hammer Jam Test** in the updated app. This creates and selects **Event Test (Synthetic)**. It has synthetic 20-minute timers and a partial wall inventory. Notifications are off for this fixture. The event and profile persist through restarts. The test event applies only to this profile; regular feeds continue to apply only to real profiles.

| Stage | What to verify |
| --- | --- |
| First 30 seconds | Home shows an upcoming test event and a live start countdown. Timers have no event strikethrough or discount. Wall prices use the normal multiplier. |
| Event starts | Cannon, Barbarian research and L.A.S.S.I timers are capped at 10 minutes from the event start. Their full durations show 20 minutes crossed out above 10 minutes. With optional 20% Gold Pass, the full-duration label changes from 16 minutes to 8 minutes. |
| Exclusions | Builder Base Cannon, Archer Tower Supercharge and Crafted Defense module do not receive an event multiplier or strikethrough. |
| During the five minutes | Open the event details. Restart the app and confirm no second reduction. Optionally use **Add Test Upgrade During / After Event** to simulate importing a Barbarian King upgrade during the event; it receives the same cap. |
| Exact event end | Home's event card disappears. Wall prices return to normal. Previously reduced timer deadlines and labels remain reduced. They do not double again. |
| After expiry | If the extra test upgrade was not added earlier, use **Add Test Upgrade During / After Event** now. Barbarian King keeps its normal imported countdown and has no event strikethrough. |
| Cleanup | **Remove Test and Test Profile** removes the synthetic profile and local event, and restores the previously selected real profile if still present. |

Run twice to check importing during the event and importing after expiry (the extra-upgrade button adds one hero per test). Run again with Gold Pass enabled. Use the fixture to test native red Cancel / blue Complete swipe actions; completing Cannon, Barbarian, L.A.S.S.I, or the Crafted Defense module advances that item's Progress entry. Enable Temporary Content in Progress to inspect Supercharges and Crafted Defenses.

This local test exercises the app's actual event reconciliation, persistence, Home card, detail page, countdowns and wall calculations. It does **not** test HTTP downloads, news popups, or the contents of a separately published feed. For those, use the remote workflow below.

### Remote publishing check

For an actual short remote event, use a fresh event ID and UTC `start` / `end` dates five minutes apart, with enough lead time to publish and fetch before `start`. Keep the same modifiers and icon as the event you want to test. Run the validator, publish the feed, then use **Grab Remote Files Now** and confirm success while the event is still upcoming. A fresh app launch fetches immediately; returning to an already running app follows the six-hour/local-day policy.

Publishing to the configured production feed affects other app installations too. Use the separate `remote_dev` feed through **Grab Remote Dev Files** for remote testing (see below). Test with disposable exported village data: reductions already applied to an upgrade are retained after event removal or expiry, and changing the event ID may make it a new event.

For malformed JSON/schema, leave a valid feed cached, publish the invalid payload on staging, and force-refresh: the refresh should report failure while the valid cache remains available. Restore the valid feed afterward. Also check the news pointer and full feed together, remote icon loading, offline cache behavior, per-Town-Hall rules, disabled events, and overlapping events. The Swift regression harness covers exact time boundaries, Gold Pass, exclusions, idempotence, skipped events, imported upgrades, and restart persistence.

## Separate development feed

`remote_dev/` now mirrors `remote/` in the same repository. Its JSON uses the same schema, and its image URLs point to `/remote_dev/images/`. Default app installations keep using `/remote`.

1. Edit the event/news payloads in `remote_dev/`. Give each new test event a fresh ID and suitable UTC dates.
2. Run `python3 tools/validate_remote_content.py remote_dev`, then commit and push that folder.
3. In the updated app, use **Settings → Debug → Grab Remote Dev Files**, directly below the live refresh button. Wait for the Development success message and check the active URL.
4. Inspect Home/News and test the event. Home displays **Development Feed Active**. The selected feed persists through restarts and normal refreshes.
5. Use **Grab Remote Files Now** to return to Live.

The two environments have independent event/news caches, last-attempt/last-success times, and last-seen news IDs. Existing live cache keys remain compatible with older builds. Development event IDs receive an internal `dev:` prefix so a copied test event ID does not mark the live event as already processed. An invalid/unavailable development feed keeps its own cached content; it does not overwrite or fall back to the live cache.

Only installations explicitly selecting Development use this folder. Test events still modify the local tracker on that installation, and switching feeds does not undo applied timer reductions. Use disposable profiles or reimport real village data afterward. If the synthetic five-minute fixture exists, its local event is paused in Development so that fixture can receive the downloaded dev events instead.

GitHub Actions validates both folders independently. No new app build is needed for later dev payload changes after installing the build containing this environment switch.


### Event removal regression check

Run the service integration check with mocked HTTP responses:

```sh
xcrun swiftc -parse-as-library -module-cache-path /tmp/clashboard-swift-module-cache clash_widgets/Models.swift clash_widgets/RemoteContentModels.swift clash_widgets/RemoteContentService.swift clash_widgets/GameFiles.swift clash_widgets/GameCatalog.swift clash_widgets/GameCatalogSync.swift tools/remote_refresh_tests/main.swift -o /tmp/clashboard-refresh-tests
/tmp/clashboard-refresh-tests
```

This checks that an empty remote event list clears saved events even when news fails, stays empty after restart, and preserves the old cache only when the event response itself is invalid. Manual Debug remote refreshes pause any local test overlay and preserve its profile for cleanup in Debug → Event Testing. News articles remain independent of event removal.
