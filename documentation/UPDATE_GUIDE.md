# Updating game data, names, and icons

The app bundles [clash_widgets/json](../clash_widgets/json) as an Xcode folder reference. This guide lives outside the app resources in `documentation/`. Use these files in this order when a game update adds an upgrade or asset.

Unless otherwise noted, game-data filenames and subfolders below are relative to `clash_widgets/json/`. Script paths are relative to the repository root; run the parser from that root.

For updates to installed apps, follow [Publish game data](GAME_CATALOG.md) after preparing the source files.

## Current update workflow

Curate confirmed Home Village and Builder Base IDs, public names, groups and images in `progress_sections.json`. Equipment is in the same file. After importing the new CSVs and adding the image assets, run:

```sh
python3 data_extraction/clash_csv_to_json.py --dry-run
python3 data_extraction/clash_csv_to_json.py
python3 tools/sync_game_catalog.py
python3 tools/sync_game_catalog.py --check
python3 tools/publish_game_catalog.py --review
```

The review identifies extracted IDs, curated entries and changed files. Confirm in-game availability before adding an ID. Sync validates curated IDs and image files and updates the import maps, hero metadata, and Town Hall and wall counts. Partial wall releases still require a confirmed `highest_wall_level_unlock_caps` value.

Both app rows and widgets use `UpgradePresentationCatalog` to read the same curated names/full icon paths, with the legacy name and asset maps as fallback. Profile hero levels and Progress both use `ProgressCatalog` for hero IDs, ordering, icons, imported levels, and Town Hall limits; there is no separate hardcoded Hero Hall table to update.

`townhall_levels.json` is used by the debug Town Hall progress totals and the dashboard wall count calculation. The dashboard can fall back to `game_constants.json`, which previously masked an empty parsed file. The CSV parser now matches building/trap names instead of the removed `Troop Housing` marker, inherits blank count cells from the previous Town Hall, and rejects missing count columns before replacing any generated files.

Supercharge availability comes from each building's explicit `miniLevels` link in `buildings.json` (the CSV `MiniLevels` column). The value identifies the matching record in `mini_levels.json`, which supplies the levels, costs, timings and Town Hall requirement. Progress, the Master List's upgrade details and imported timers follow this link. A building already in the catalog needs no additional curated entry when it gets a supercharge. Progress also checks the overall maximum building level and Town Hall requirement. Hero maximum levels come from the generated hero and Hero Hall data.

## What each file controls

| File | Edit when | Effect |
| --- | --- | --- |
| `parsed_json_files/<type>.json` | Generated from a new CSV | Levels, upgrade times, costs, and internal names. Do not hand edit; the parser replaces it. |
| `json_maps/<type>_json_map.json` | A new or renamed CSV entry needs a human readable `displayName` | ID/internal name lookup. The parser creates new entries and preserves `displayName` for entries it matches by ID. Review its diff report after every run. |
| `mapping.json` | A game ID needs a canonical display name | ID to name lookup for imported upgrades. For seasonal defenses, this takes precedence over the JSON map in the app dashboard. |
| `asset_map.json` | A display name does not naturally match its image set name | Display name to image slug. The app builder rows and Asset Map debug screen read the selected catalog. This file does not add an image by itself. |
| `progress_sections.json` | A confirmed item, category, icon, season or equipment assignment changes | Edit the corresponding entry in `sections`, `builderBase` or `equipment`. |
| `game_constants.json` | The maximum Town Hall, wall count/level, or partial wall release changes | Update `max_town_hall_level`, `wall_counts_by_th`, and `highest_wall_level_unlock_caps` using confirmed data. The dashboard reads wall unlock caps from this file. |
| `clash_widgets/Assets.xcassets/<folder>/<slug>.imageset/` (repository root) | A new icon is needed | Add the image and its `Contents.json`. The folder and slug must match the image name requested by the screen. |

App and widget upgrade rows resolve curated names and image paths by game ID. The generated maps provide fallbacks for other imported records and older aliases.

## Update checklist by type

Start with decrypted UTF-8 CSVs in [data_extraction/extraxted_data/](../data_extraction/extraxted_data). The directory name really is `extraxted_data`. [data_extraction/process_logic.sh](../data_extraction/process_logic.sh) is an earlier extraction step: it expects a `logic/` folder in its current directory, strips the file header, runs `sce`, and writes decrypted CSVs to `processed_csvs/`. Copy the resulting CSVs into `extraxted_data/` before running `python3 data_extraction/clash_csv_to_json.py` from the repository root. That parser processes **all** expected CSVs, replaces the generated JSON files, updates the JSON maps, and prints added/removed/renamed entries. Review its output and diff before editing the hand maintained files below.

| Update | CSV → generated parsed file / JSON map | Hand maintained files and action | App image folder |
| --- | --- | --- | --- |
| Home Village buildings, traps and walls | `buildings.csv` and `traps.csv` | Add the confirmed ID to the corresponding group in `sections`. Use an item-level `category` for finer grouping when needed. | `buildings_home/` or `resources/` |
| Builder Base | Buildings, troops, traps or hero CSV | Add the confirmed ID to the corresponding `builderBase` group. | `builder_base/` |
| Troops and siege machines | `characters.csv` | Add to the appropriate Troops, Squads or Siege Machines section. | `lab/` |
| Spells, heroes, guardians and pets | Corresponding CSV | Add to the matching Home Village section. Sync derives profile hero metadata. | `lab/`, `heroes/`, `buildings_home/` or `pets/` |
| Supercharges | `mini_levels.csv` and the building's `MiniLevels` link | Review the active link and requirements on the curated building. | Underlying building's image |
| Crafted defenses | `seasonal_defense_archetypes.csv` and `seasonal_defense_modules.csv` | Add a scheduled group with archetype IDs and public names. Sync resolves the modules. | `crafted_defenses/` |
| Town Hall weapons and counts | `weapons.csv` and `townhall_levels.csv` | Review generated costs, counts and unlocks. Confirm partial wall caps. | `buildings_home/` or `town_hall/` |
| Hero equipment | Profile equipment name and in-game prices | Add `{name, hero, rarity}` to the `equipment` array. Edit `ore_costs.json` for price curves. | `equipment/` |

See [the publishing guide](GAME_CATALOG.md) for the catalog structure and seasonal example.

### Preview before replacing game data

The parser validates that all expected files exist and contain named CSV rows before writing outputs. This catches missing files and common encrypted/empty inputs; it does not prove that an updated schema is compatible.

```sh
python3 data_extraction/clash_csv_to_json.py --input-dir /path/to/decrypted/csvs --dry-run
```

This performs conversion against temporary copies of the current JSON maps, prints the usual name/ID diff, and deletes its temporary outputs. Bundled JSON and curated display names stay unchanged. After reviewing the report and CSV columns, run the same command without `--dry-run` to replace the generated files. Back up the previous CSVs first.

### Seasonal defense example

For `103000011`, the dashboard currently resolves `mapping.json` name `Hot Candle` → `asset_map.json` slug `hot_candle` → `Assets.xcassets/crafted_defenses/hot_candle.imageset`. The `seasonal_defense_archetypes_json_map.json` entry can still contain the game/internal name `Inferno Candle`; its `displayName` is also used by debug and fallback lookups, so keep it understandable, but the dashboard uses the mapped public name when the archetype ID exists in `mapping.json`.

### Widget and other screens

The WidgetKit extension compiles **both** `clash_widgets/Assets.xcassets` and `ClashDashWidget/Assets.xcassets` in its Resources phase. New app image sets are therefore already available to widgets; do not duplicate them in the widget catalog. The widget bundles the same `progress_sections.json`, `mapping.json`, and `asset_map.json` used by `UpgradePresentationCatalog` in the app. Names and icons resolve by game ID first, so existing saved rows pick up corrected labels without reimporting. Verify the app screen and widget separately. Equipment art is looked up using the equipment name in the catalog.

## Quick checks

1. Confirm each new ID and chosen name in `mapping.json`, and each display name/slug pair in `asset_map.json` where needed.
2. Confirm the matching `.imageset/Contents.json` names an existing image. With a namespaced catalog folder, the compiled asset name is `<folder>/<slug>`.
3. Review the parser's diff report for unexpected removals or changed IDs, especially seasonal archetypes (their IDs are generated from CSV order).
4. Test a [development catalog release](GAME_CATALOG.md) or build and run the app when updating the bundled baseline. Check the relevant app screen, Asset Map debug screen, and widget separately if the widget should show the item.

For the staged Town Hall 19 artwork and remaining launch work, see [TH19_PREPARATION.md](TH19_PREPARATION.md).

Regression checks for these paths:

```sh
python3 tools/game_update_tests.py
python3 tools/catalog_tests/run.py
python3 tools/check_th19_readiness.py --strict
```
