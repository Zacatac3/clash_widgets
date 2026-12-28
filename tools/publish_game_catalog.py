#!/usr/bin/env python3
"""Prepare a GitHub game release from the app's existing JSON and image sets. Never pushes."""
import argparse
from dataclasses import dataclass
from datetime import datetime
from difflib import unified_diff
import hashlib
import json
from pathlib import Path
import re
import struct
import subprocess
import sys

sys.dont_write_bytecode = True
from sync_game_catalog import ROOT, read, synchronize

APP = ROOT / "clash_widgets"
DATA = APP / "json"
BASE = ROOT / "tools/game_asset_baseline.json"
FOLDERS = "equipment crafted_defenses lab heroes buildings_home builder_base pets town_hall resources".split()
PATTERNS = ("*.json", "parsed_json_files/*.json", "json_maps/*.json")


INDEXES = {"assets/README.md"} | {f"assets/{folder}/README.md" for folder in FOLDERS}
RETIRED_TABLES = {
    "json/equipment_data.json",
    "json/master_lists/home_village_master_upgrades.json",
    "json/master_lists/builder_base_master_upgrades.json",
}
CATALOG_PATHS = {"dev": "remote_dev", "live": "remote", "bundle": "clash_widgets/json"}


def catalog_sections(catalog):
    for village, key in [("home", "sections"), ("builder", "builderBase")]:
        for section in catalog[key]:
            yield village, section


def curated_entries(catalog):
    entries = {}
    for village, section in catalog_sections(catalog):
        for group in section["groups"]:
            for item in group["items"]:
                game_id = item["id"]
                category = item.get("category", group.get("category", group["id"]))
                if type(game_id) is not int or game_id <= 0 or game_id in entries or not category or not item["name"]:
                    raise ValueError(f"Duplicate or invalid catalog entry: {item}")
                entries[game_id] = (village, section["domain"], category, item["name"])
    return entries


def git(root, *args):
    result = subprocess.run(["git", "-C", str(root), *args], capture_output=True)
    if result.returncode:
        raise ValueError(result.stderr.decode().strip())
    return result.stdout


def manifest_history(root, path):
    for revision in git(root, "log", "--format=%H", "--", path).decode().splitlines():
        try:
            manifest = json.loads(git(root, "show", f"{revision}:{path}"))
        except ValueError:
            continue  # The manifest was deleted at this revision.
        yield revision, manifest


@dataclass
class CatalogSnapshot:
    root: Path
    feed: str
    manifest: dict
    revision: str | None

    @property
    def label(self):
        location = f" ({self.revision[:10]})" if self.revision else ""
        return f"{self.feed} v{self.manifest['version']}{location}"

    def json_file(self, key):
        directory = CATALOG_PATHS[self.feed]
        relative = (f"{directory}/{key.removeprefix('json/')}" if self.feed == "bundle"
                    else f"{directory}/game/{key}")
        if self.revision:
            data = git(self.root, "show", f"{self.revision}:{relative}")
        else:
            path = self.root / relative
            data = path.read_bytes() if path.is_file() else b""
        expected = self.manifest["files"][key]
        if digest(data) == expected:
            return data
        if self.feed == "bundle" and self.revision is None:
            # Source JSON can have edits for the next release. Find the stamped bytes.
            for revision, manifest in manifest_history(self.root, f"{directory}/game_manifest.json"):
                if manifest == self.manifest:
                    candidate = git(self.root, "show", f"{revision}:{relative}")
                    if digest(candidate) == expected:
                        return candidate
        raise ValueError(f"{self.label} does not match its manifest for {key}")


def load_snapshot(selector, root=ROOT):
    match = re.fullmatch(r"(dev|live|bundle)(?::([1-9][0-9]*)|@(.+))?", selector)
    if not match:
        raise ValueError(f"Invalid catalog {selector!r}. Use dev, live or bundle, optionally with :VERSION or @REF")
    feed, number, ref = match.groups()
    path = f"{CATALOG_PATHS[feed]}/game_manifest.json"
    if ref:
        revision = git(root, "rev-parse", "--verify", "--end-of-options", f"{ref}^{{commit}}").decode().strip()
        manifest = json.loads(git(root, "show", f"{revision}:{path}"))
        return CatalogSnapshot(root, feed, manifest, revision)
    manifest = read(root / path)
    if number is None or manifest["version"] == int(number):
        return CatalogSnapshot(root, feed, manifest, None)
    for revision, manifest in manifest_history(root, path):
        if manifest["version"] == int(number):
            return CatalogSnapshot(root, feed, manifest, revision)
    raise ValueError(f"{feed} v{number} was not found in this checkout or branch history. Fetch the history or specify @REF")


def diff_catalogs(before, after, details=False):
    print(f"{before.label} → {after.label}")
    old, new = before.manifest["files"], after.manifest["files"]
    changed = sorted(path for path in old.keys() | new.keys() if old.get(path) != new.get(path))
    if not changed:
        print("Catalog file hashes match.")
        return
    for path in changed:
        if path.startswith("assets/"):
            old_art = old[path][:12] if path in old else "no override"
            new_art = new[path][:12] if path in new else "no override"
            print(f"  image {path}: {old_art} → {new_art}")
        else:
            status = "added" if path not in old else "removed" if path not in new else "changed"
            print(f"  {status} {path}")

    catalog = "json/progress_sections.json"
    if catalog in changed and catalog in old and catalog in new:
        def equipment(snapshot):
            data = json.loads(snapshot.json_file(catalog))
            return {item["name"]: (item["hero"], item["rarity"]) for item in data["equipment"]}

        old_items, new_items = equipment(before), equipment(after)
        for name in sorted(old_items.keys() | new_items.keys()):
            if old_items.get(name) != new_items.get(name):
                print(f"  equipment {name}: {old_items.get(name)} → {new_items.get(name)}")

    if details:
        for path in changed:
            if path.startswith("json/"):
                old_lines = before.json_file(path).decode().splitlines() if path in old else []
                new_lines = after.json_file(path).decode().splitlines() if path in new else []
                for line in unified_diff(old_lines, new_lines, f"{before.label}/{path}",
                                         f"{after.label}/{path}", lineterm=""):
                    print(line)


def asset_indexes(files):
    """Git tracks each asset directory through its human-readable inventory. No client fetches these."""
    def table(name):
        return json.loads(files[f"json/{name}.json"])

    catalog = table("progress_sections")
    entries = curated_entries(catalog)
    labels = {}

    def record(path, label):
        labels.setdefault(path, []).append(label)

    for _, section in catalog_sections(catalog):
        for group in section["groups"]:
            for item in group["items"]:
                _, domain, category, name = entries[item["id"]]
                icon = item.get("image") or item.get("imagePattern", "").replace("{level}", "1")
                if icon:
                    record(f"assets/{group['assetFolder']}/{icon}.png",
                           f"{name} ({item['id']}) · {domain} / {category}")
                elif group["assetFolder"] == "builder_base":
                    slug = re.sub(r"[^a-z0-9]+", "_", name.lower()).strip("_")
                    record(f"assets/builder_base/{slug}.png", f"{name} ({item['id']}) · {domain} / {category}")
    for item in catalog["equipment"]:
        slug = re.sub(r"[^a-z0-9]+", "_", item["name"].lower()).strip("_")
        record(f"assets/equipment/{slug}.png", f"{item['name']} · {item['hero']} · {item['rarity']}")

    paths = set(read(BASE)) | {k for k in files if k.startswith("assets/")}
    indexes = {}
    overview = ["# Game artwork", "",
                "Each folder matches a game image namespace in [Assets.xcassets](../../../clash_widgets/Assets.xcassets). "
                "Edit the source image set and run the [publisher](../../../documentation/GAME_CATALOG.md). "
                "The publisher copies new or changed PNGs here. The original artwork stays in the app.", "",
                "The [upgrade catalog](../json/progress_sections.json) lists curated items, categories and equipment.", "",
                "| Folder | Known icons | Remote PNGs |", "| --- | ---: | ---: |"]
    for folder in FOLDERS:
        selected = sorted(p for p in paths if p.startswith(f"assets/{folder}/"))
        overview.append(f"| [{folder}]({folder}/) | {len(selected)} | {sum(p in files for p in selected)} |")
        rows = [f"# {folder}", "",
                f"Edit [source image sets](../../../../clash_widgets/Assets.xcassets/{folder}) and regenerate "
                "this directory with the [publisher](../../../../documentation/GAME_CATALOG.md). "
                "File names are case-sensitive. Bundled icons need no upload unless their artwork changes.", "",
                "| PNG name | Available from | Catalog use |", "| --- | --- | --- |"]
        for path in selected:
            filename = Path(path).name
            source = f"[Remote]({filename})" if path in files else "Bundle"
            usage = " · ".join(labels.get(path, [])) or "Supporting artwork"
            if re.fullmatch(r"wall_\d+.png", filename):
                usage = "Wall level " + Path(path).stem[5:]
            if folder == "town_hall":
                usage = "Town Hall badge"
            rows.append(f"| `{filename}` | {source} | {usage} |")
        missing = sorted(p for p in labels.keys() - paths if p.startswith(f"assets/{folder}/"))
        if missing:
            rows += ["", "## Entries without a dedicated icon", ""]
            for path in missing:
                rows.append(f"- {', '.join(labels[path])} has no `{Path(path).name}` in this folder.")
        indexes[f"assets/{folder}/README.md"] = "\n".join(rows) + "\n"
    indexes["assets/README.md"] = "\n".join(overview) + "\n"
    return indexes


def review(folder, data=DATA):
    """Compare the working data to one prepared release without touching either tree."""
    published = folder / "game/json"
    def inventory(root):
        def table(name):
            return read(root / (name + ".json"))
        records = {item["id"]: (file.stem, item["internalName"])
                   for file in (root / "parsed_json_files").glob("*.json")
                   for item in read(file) if "id" in item}
        catalog = table("progress_sections")
        equipment = {item["name"]: (item["hero"], item["rarity"]) for item in catalog["equipment"]}
        return records, curated_entries(catalog), catalog["builderBaseExtras"], equipment

    old, previous, old_named, old_items = inventory(published)
    new, current, named, items = inventory(data)
    manifest = read(folder / "game_manifest.json")
    version = manifest["version"]
    print(f"{folder.name} v{version} → working files. Run catalog sync first for the full category diff.")
    for game_id in sorted(new.keys() | old.keys()):
        if new.get(game_id) != old.get(game_id):
            status = "curated ID" if game_id in current or game_id in previous else "source data only"
            print(f"  {status} {game_id}: {old.get(game_id)} → {new.get(game_id)}")
    for label, before, after in (("catalog", previous, current), ("Builder Base extra", old_named, named),
                                 ("equipment", old_items, items)):
        for key in sorted(before.keys() | after.keys()):
            if before.get(key) != after.get(key):
                print(f"  {label} {key}: {before.get(key)} → {after.get(key)}")
    for pattern in PATTERNS:
        for file in sorted(data.glob(pattern)):
            if file.stem in {"game_manifest", "gradient_config"}:
                continue
            relative = file.relative_to(data)
            old_file = published / relative
            if not old_file.exists() or file.read_bytes() != old_file.read_bytes():
                print(f"  changed file {relative}")
    base = read(BASE)
    previous_art = {key: value for key, value in manifest["files"].items() if key.startswith("assets/")}
    current_art = {key: digest(content) for key, content in images(data.parent)}
    for key in sorted(current_art.keys() | previous_art.keys() | base.keys()):
        if current_art.get(key) != previous_art.get(key, base.get(key)):
            print(f"  {'changed' if key in current_art else 'missing'} image {key}")
    home = sum(entry[0] == "home" for entry in current.values())
    print(f"{len(new)} extracted IDs, {home} Home Village IDs, {len(current)-home} Builder Base IDs, "
          f"{len(named)} Builder Base extras, {len(items)} equipment entries.")


def digest(data):
    return hashlib.sha256(data).hexdigest()


def images(app=APP):
    for folder in FOLDERS:
        for path in sorted((app / "Assets.xcassets" / folder).glob("*.imageset")):
            sources = [entry["filename"] for entry in read(path / "Contents.json")["images"] if entry.get("filename")]
            if not sources:
                continue
            if len(sources) != 1:
                raise ValueError(f"Expected one universal PNG in {path}")
            yield f"assets/{folder}/{path.stem}.png", (path / sources[0]).read_bytes()


def validate(files):
    if len(files) > 1500 or sum(map(len, files.values())) > 100_000_000:
        raise ValueError("Catalog too large")
    if RETIRED_TABLES.intersection(files):
        raise ValueError("Village entries and equipment now belong in progress_sections.json")
    icons = set(read(BASE))
    for name, content in files.items():
        if not 0 < len(content) <= 16_000_000:
            raise ValueError(f"Bad size for {name}")
        if name.startswith("assets/"):
            if name.split("/")[1] not in FOLDERS or not re.fullmatch(r"assets/[A-Za-z0-9_]+/[A-Za-z0-9_-]+\.png", name) or not content.startswith(b"\x89PNG\r\n\x1a\n"):
                raise ValueError(f"Invalid PNG path or signature: {name}")
            if not all(0 < d <= 4096 for d in struct.unpack(">II", content[16:24])):
                raise ValueError(f"Oversized image: {name}")
            icons.add(name)
        elif not json.loads(content):
            raise ValueError(f"Empty JSON: {name}")

    def table(name):
        return json.loads(files[f"json/{name}.json"])

    def icon(folder, slug):
        if f"assets/{folder}/{slug}.png" not in icons:
            raise ValueError(f"Missing image: {folder}/{slug}")

    curves = table("ore_costs")
    if set(curves) != {"epic", "epic2", "common", "legendary"}:
        raise ValueError("Unexpected equipment curves")
    for name, rows in curves.items():
        if not 1 <= len(rows) <= 200:
            raise ValueError(name)
        for level, row in enumerate(rows, 1):
            amounts = [row[key] for key in ("shiny", "glowy", "starry")]
            if (row["level"] != level or any(type(n) is not int or not 0 <= n <= 1000000 for n in amounts)
                    or (level == 1 and any(amounts)) or (name == "common" and row["starry"])):
                raise ValueError(f"Invalid {name} row {level}")
    catalog = table("progress_sections")
    if catalog["schemaVersion"] != 4:
        raise ValueError("Unsupported upgrade catalog schema")
    for key, domains in (("sections", {"buildings", "lab", "pets", "walls"}),
                         ("builderBase", {"buildings", "star_lab", "walls"})):
        sections = catalog[key]
        if {s["domain"] for s in sections} != domains or len({s["id"] for s in sections}) != len(sections):
            raise ValueError(f"Invalid {key} sections or domains")
    if any(not key or key.isdigit() or not name for key, name in catalog["builderBaseExtras"].items()):
        raise ValueError("Invalid Builder Base extras")
    heroes = {hero["displayName"] for hero in table("heroes_config")}
    equipment = set()
    for item in catalog["equipment"]:
        name = item["name"].lower()
        if not name or name in equipment or item["hero"] not in heroes or item["rarity"] not in curves:
            raise ValueError(f"Invalid or duplicate equipment: {item}")
        equipment.add(name)
        icon("equipment", re.sub(r"[^a-z0-9]+", "_", name).strip("_"))

    entries = curated_entries(catalog)
    mapping = table("mapping")
    for game_id, (_, domain, category, name) in entries.items():
        if mapping.get(str(game_id)) != name:
            raise ValueError(f"Mismatched catalog name for {game_id} in {domain}/{category}")
    dates = set()
    archetypes = {entry["id"]: entry for entry in table("parsed_json_files/seasonal_defense_archetypes")}
    for village, section in catalog_sections(catalog):
        records = {entry["id"]: entry for entry in table("parsed_json_files/" + section["levels"])}
        crafted = section["id"] == "crafted_defenses"
        for group in section["groups"]:
            if crafted:
                start = group.get("startsAt")
                if start is not None:
                    start = datetime.strptime(start, "%Y-%m-%dT%H:%M:%SZ")
                if start in dates:
                    raise ValueError("Duplicate season start")
                dates.add(start)
            if not group["items"]:
                raise ValueError(f"Empty group {group['id']}")
            for item in group["items"]:
                image = item.get("image") or item.get("imagePattern", "").replace("{level}", "1")
                if image or village == "home":
                    icon(group["assetFolder"], image)
                if crafted:
                    modules = [records[mid]["internalName"] for mid in item["moduleIds"]]
                    if not modules or modules != archetypes[item["id"]]["modules"]:
                        raise ValueError(f"Incorrect modules for {item['name']}")
                elif not records[item["id"]]["levels"]:
                    raise ValueError(f"Missing levels for {item['name']}")
    if None not in dates:
        raise ValueError("Keep one default defense group without startsAt")


def prepare(folder, version=None, bundle=False, *, check=False):
    output = folder / "game"
    manifest = folder / "game_manifest.json"
    old = read(manifest) if manifest.exists() else {}
    if check:
        files = {p.relative_to(output).as_posix(): p.read_bytes() for p in output.rglob("*")
                 if p.is_file() and not p.name.startswith(".") and p.relative_to(output).as_posix() not in INDEXES}
        version = old["version"]
    else:
        if version is None:
            bundled_manifest = DATA / "game_manifest.json"
            bundled_version = read(bundled_manifest)["version"] if bundled_manifest.is_file() else 0
            version = max(old.get("version", 0), bundled_version) + 1
        changes, _ = synchronize(check=True)
        if changes:
            raise ValueError("Run python3 tools/sync_game_catalog.py first")
        files = {"json/" + p.relative_to(DATA).as_posix(): p.read_bytes() for pattern in PATTERNS
                 for p in DATA.glob(pattern) if p.stem not in {"game_manifest", "gradient_config"}}
        base = read(BASE)
        files.update({name: content for name, content in images() if base.get(name) != digest(content)})
    validate(files)
    indexes = asset_indexes(files)
    if check:
        for name, text in indexes.items():
            if (output / name).read_text() != text:
                raise ValueError(f"Stale asset index: {name}")
    result = dict(schemaVersion=1, version=version, files={name: digest(files[name]) for name in sorted(files)})
    if type(version) is not int or version < 1:
        raise ValueError("Expected a positive catalog version")
    if check:
        if old != result:
            raise ValueError("Game manifest does not match files")
        required = {name for name in read(DATA / "game_manifest.json")["files"] if name.startswith("json/")}
        if required != {name for name in files if name.startswith("json/")}:
            raise ValueError("Incompatible game JSON inventory")
    else:
        if old and result != old and version <= old["version"]:
            raise ValueError(f"Use a version higher than {old['version']}")
        if old:
            key = "json/progress_sections.json"
            previous = read(output / key)
            catalog = json.loads(files[key])
            previous_equipment = previous.get("equipment")
            if previous_equipment is None:
                previous_equipment = read(output / "json/equipment_data.json")["equipment"]
            equipment = {item["name"].lower() for item in catalog["equipment"]}
            if {item["name"].lower() for item in previous_equipment} - equipment:
                raise ValueError("Keep previous equipment in the upgrade catalog")

            def crafted_ids(snapshot):
                return {item["id"] for section in snapshot["sections"] if section["id"] == "crafted_defenses"
                        for group in section["groups"] for item in group["items"]}

            if crafted_ids(previous) - crafted_ids(catalog):
                raise ValueError("Keep crafted defense history in the upgrade catalog")
        for name, data in files.items():
            path = output / name
            path.parent.mkdir(parents=True, exist_ok=True)
            if not path.exists() or path.read_bytes() != data:
                path.write_bytes(data)
        for name in old.get("files", {}).keys() - files.keys():
            if name in RETIRED_TABLES or re.fullmatch(r"assets/[A-Za-z0-9_]+/[A-Za-z0-9_-]+\.png", name):
                (output / name).unlink(missing_ok=True)
        for name, text in indexes.items():
            path = output / name
            path.parent.mkdir(parents=True, exist_ok=True)
            if not path.exists() or path.read_text() != text:
                path.write_text(text)
        encoded = json.dumps(result, indent=2) + "\n"
        manifest.write_text(encoded)
        if bundle:
            (DATA / "game_manifest.json").write_text(encoded)
    print(f"{folder.name} game catalog v{version}: {len(files)} files validated")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dev", action="store_true", help="Target remote_dev instead of remote")
    parser.add_argument("--bundle", action="store_true", help="Stamp the live version into the next app build")
    action = parser.add_mutually_exclusive_group()
    action.add_argument("--version", type=int, help="Use an explicit version instead of the next version")
    action.add_argument("--check", action="store_true")
    action.add_argument("--review", action="store_true", help="Show extracted IDs and curated changes separately")
    action.add_argument("--diff", nargs=2, metavar=("BEFORE", "AFTER"),
                        help="Compare dev, live or bundle, optionally with :VERSION or @REF")
    parser.add_argument("--details", action="store_true", help="Include unified JSON diffs with --diff")
    args = parser.parse_args()
    if args.bundle and (args.dev or args.check or args.review or args.diff):
        parser.error("--bundle requires live catalog generation")
    if args.details and not args.diff:
        parser.error("--details requires --diff")
    if args.diff and args.dev:
        parser.error("Choose dev, live or bundle directly in --diff")
    try:
        folder = ROOT / ("remote_dev" if args.dev else "remote")
        if args.diff:
            diff_catalogs(*(load_snapshot(selector) for selector in args.diff), details=args.details)
        elif args.review:
            review(folder)
        else:
            prepare(folder, args.version, args.bundle, check=args.check)
    except (KeyError, ValueError, TypeError, OSError, struct.error) as error:
        parser.exit(1, f"Catalog error: {error}\n")
