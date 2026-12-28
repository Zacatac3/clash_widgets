# Publish game data without rebuilding Clashboard

Ship the catalog-enabled app once. After that, use the same JSON and Xcode image sets you already maintain. The publishing script prepares the files for GitHub locally. It does not upload anything. The app reads public HTTPS files from the same branch and base URL as News. No player exports, credentials or account data go in either feed.

## The curated upgrade catalog

Edit [progress_sections.json](../clash_widgets/json/progress_sections.json) for confirmed game IDs, public names, artwork and categories. The app and widget ship a copy, and the publisher copies the same file to live and development.

| Catalog key | Content |
| --- | --- |
| `sections` | Home Village upgrades in Progress and Share Progress order. The crafted defenses section includes scheduled and historical seasons. |
| `builderBase` | Builder Base upgrades for the Master List and imported upgrade labels and icons. |
| `builderBaseExtras` | Named Builder Base entries without upgrade IDs, such as Boat. |
| `equipment` | Equipment names, hero assignments and rarity keys. Prices come from [ore_costs.json](../clash_widgets/json/ore_costs.json). |

A section's `domain` identifies its broad category, such as `buildings` or `lab`. An entry uses its group's ID as the detailed category, with optional `category` overrides on the group or item. For example, Blacksmith has `"category": "utility"` inside the Army Progress group. The Master List and Home Village totals use these classifications. Supercharges follow the active mini-level links for curated buildings.

The CSV parser can extract unreleased and internal records. Its tables supply levels, costs, times and module links. Add an ID to the catalog after confirming in-game availability. Sync updates the derived name and icon maps, hero metadata and Town Hall counts. Review existing level changes and supercharge links before publishing.

Use `--review` after sync and before regenerating a feed to see raw ID changes, category changes and changed files. Check the JSON diffs for levels, times and costs. See the [live asset inventory](../remote/game/assets/README.md) or [dev asset inventory](../remote_dev/game/assets/README.md) for expected filenames.

## Compare catalogs

`--diff` compares two manifests and reports changed files, image hashes and equipment assignments. Add `--details` for the line-by-line JSON changes, including upgrade costs and times.

```sh
python3 tools/publish_game_catalog.py --diff dev:3 dev:5
python3 tools/publish_game_catalog.py --diff live dev
python3 tools/publish_game_catalog.py --diff bundle dev --details
python3 tools/publish_game_catalog.py --diff dev@origin/main dev
```

`dev` and `live` select the prepared feeds in your checkout. `bundle` selects the stamped app snapshot. A version suffix such as `:3` can also find a catalog committed in the current branch's Git history. Use an explicit Git ref, such as `@origin/main` or `@50cf97d`, to select a different branch or an exact commit. Commit each release to keep it available for later comparisons.

## How versions work

[Live](../remote/game_manifest.json) and [dev](../remote_dev/game_manifest.json) each have an increasing `version` for the complete game catalog. The [bundled snapshot](../clash_widgets/json/game_manifest.json) tracks the version that ships with the app. These versions are independent of app build numbers, news IDs and events. `schemaVersion` describes the manifest format. Leave it at 1 for content updates. The catalog itself uses schema 4, which requires the app build that reads the consolidated format.

The publisher adds one to the selected feed's version in the current checkout. If the bundled version is higher, it adds one to that version so the app can accept the update. Bring the checkout up to date with the branch you plan to publish to. Use `--version N` to set a number explicitly. Each generation without a version flag increments the selected feed.

Each JSON file and remote PNG has a SHA-256 digest in `files`. A release can change a single icon, an entire set of tables or both. The app ignores older releases and reuses matching files from its bundle or selected cache. A reused version with different hashes is rejected. Index READMEs are for browsing on GitHub and never downloaded by the app. News and event images stay in each feed's `images/` directory.

## Release a change

1. Edit the sources in `clash_widgets/json/` and `clash_widgets/Assets.xcassets/`. For an equipment-only update, skip the CSV parser. For a game update, follow the [CSV conversion steps](UPDATE_GUIDE.md) and review the ID changes.
2. Run the commands below from the repository root. Each published version identifies one immutable set of file hashes.

```sh
python3 tools/sync_game_catalog.py
python3 tools/publish_game_catalog.py --dev --review
python3 tools/publish_game_catalog.py --dev
python3 tools/publish_game_catalog.py --dev --check
```

3. Review and publish `remote_dev/game/` and `remote_dev/game_manifest.json` together on the configured branch. In an installed build, use **Settings → Debug → Grab Remote Dev Files**. Check the game catalog version, names, icons, timers and totals. Fix rejected data in the source and generate a higher version. Use a disposable village for event testing.
4. Prepare the same source for live with the next live version. Include `--bundle` to stamp the matching data version into the app and widget for future builds.

```sh
python3 tools/publish_game_catalog.py --review
python3 tools/publish_game_catalog.py --bundle
python3 tools/publish_game_catalog.py --check
```

5. Review and publish `remote/game/` and `remote/game_manifest.json` together. Keep the source edits, image sets and `clash_widgets/json/game_manifest.json` in version control for the next build. Use **Grab Remote Files Now** to return to live. The script rejects a changed release under a reused version number. To correct a published error, publish corrected data under a higher number.

The two feeds have independent on-device caches. A newer installed bundle supersedes an older cached release. When building, use source files matching the stamped live manifest. Keep development-only changes out of release builds. A development version must exceed the bundled version to be selected.

## Equipment and ore

Append an entry to the catalog's `equipment` array using the exact profile API name and a hero from `heroes_config.json`. For example, the current catalog includes this entry.

```json
{ "name": "Blizzard Axe", "hero": "Barbarian King", "rarity": "legendary" }
```

Use one universal PNG in `equipment/blizzard_axe.imageset` with its normal `Contents.json`. The slug is the lowercase name with punctuation and spaces collapsed to underscores. Replace the PNG in the same set to correct artwork. The initial Blizzard Axe image was generated from the supplied reference and can be replaced with the official asset.

Each array in `ore_costs.json` starts with free level 1. A row gives the price to **reach** that level. The length sets the overall cap. Keep all existing names in the equipment array so owned levels and hidden-item settings continue matching.

| JSON key | Appearance | Initial max | Shiny | Glowy | Starry |
| --- | --- | ---: | ---: | ---: | ---: |
| common | Common, blue | 18 | 27,260 | 1,920 | 0 |
| epic | Epic, pink | 27 | 56,060 | 3,720 | 480 |
| epic2 | Epic, pink | 27 | 56,060 | 3,550 | 430 |
| legendary | Legendary, yellow | 33 | 79,760 | 5,100 | 705 |

All existing Epics use `epic`. Change one item's key to `epic2` when its prices change. Edit a curve to reprice all items using it. The initial `epic2` rows match Legendary through level 27. They can evolve independently.

## Schedule a crafted-defense season

Keep the original undated group and previous dated groups in the `crafted_defenses` section of `progress_sections.json`. Append a group using [the Capital example](../remote/examples/crafted_defenses.json). Its December 31 timestamp, names and slugs are examples. It is outside the active catalog. Confirm the official start in UTC and supply a PNG image set in `crafted_defenses/` for each slug before publishing.

Use a unique group ID, a UTC `startsAt` such as `2026-12-31T08:00:00Z`, and the archetype IDs from the extracted data. The existing files already contain 103000014 through 103000016. The sync script resolves their module IDs from the generated archetype and module JSON, then updates the name and icon maps. Keep historical IDs, modules and art available. Check for ID reuse or reordering after each CSV import.

The latest group whose start has passed appears in Progress, even offline if installed in advance. The shared event clock wakes at the boundary. On return from background the app uses the current time. Running upgrades retain their original deadlines and names. A same-village export that omits a retired defense keeps its unfinished timer until completion. An export that still includes the old defense supplies its current status.

## Buildings, units and assets

Continue using [the game update guide](UPDATE_GUIDE.md) for new buildings, units, hero unlocks, wall caps and supercharges. The release includes parsed JSON, JSON maps, the curated catalog, constants, hero config, ore costs and name/icon maps. The publisher compares PNGs with the original shipped inventory in `tools/game_asset_baseline.json`. Keep that baseline fixed so older installations can fetch all later additions and replacements. Changed art appears at `game/assets/<folder>/<slug>.png`. Use one PNG per image set, at most 4096 pixels per side and 16 MB per file.

The app checks `game_manifest.json` on first open each local day, after a build change, and on forced refresh. It reuses matching cached or bundled files, verifies SHA-256 hashes and validates a complete snapshot before switching the app and widgets. A failed download keeps the last working data and permits a retry on a later foreground refresh after 15 minutes. Publish scheduled changes ahead of time to reach devices that open infrequently.

This supports data changes within the existing file formats, categories, import rules and image namespaces. A new export schema, gameplay mechanic, rarity appearance, source file type or UI feature can require an app release. Only data and images are downloaded.

Run `python3 tools/game_catalog_tests/run.py` on macOS with Xcode for simulated releases, rollover, pricing, cache and failure checks.
