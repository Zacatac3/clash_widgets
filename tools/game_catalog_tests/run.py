"""Exercise the production installer with real files, a future season and a faulty release."""
from contextlib import redirect_stdout
import io
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[2]
sys.dont_write_bytecode = True
sys.path.insert(0, str(root / "tools"))
from sync_game_catalog import synchronize, read
from publish_game_catalog import review

with tempfile.TemporaryDirectory(prefix="clashboard-download-") as temp:
    temp = Path(temp)
    app = temp / "clash_widgets"
    source = root / "clash_widgets"
    shutil.copytree(source / "json", app / "json")
    assets = app / "Assets.xcassets"
    folder = assets / "crafted_defenses"
    folder.mkdir(parents=True)
    for child in (source / "Assets.xcassets").iterdir():
        if child.name != folder.name:
            (assets / child.name).symlink_to(child)
    for child in (source / "Assets.xcassets/crafted_defenses").iterdir():
        (folder / child.name).symlink_to(child)
    # An extracted unit and its generated lookup must never opt it into the game catalog.
    data = app / "json"
    path = data / "parsed_json_files/characters.json"
    raw = read(path)
    raw.append(dict(raw[0], id=4999999, internalName="UnreleasedFixture"))
    path.write_text(json.dumps(raw))
    path = data / "json_maps/characters_json_map.json"
    lookup = read(path)
    lookup["UnreleasedFixture"] = dict(id=4999999, internalName="UnreleasedFixture", displayName="Unreleased")
    path.write_text(json.dumps(lookup))
    assert synchronize(temp, check=True)[0] == []
    # Preserve a finer manual classification within an existing Progress section.
    path = data / "progress_sections.json"
    catalog = read(path)
    blacksmith = next(item for section in catalog["sections"] for group in section["groups"]
                      for item in group["items"] if item["id"] == 1000070)
    blacksmith["category"] = "army"
    path.write_text(json.dumps(catalog))
    assert synchronize(temp, check=True)[0] == []
    output = io.StringIO()
    with redirect_stdout(output):
        review(root / "remote", data)
    report = output.getvalue()
    assert "source data only 4999999" in report and "catalog 4999999" not in report
    assert any("catalog 1000070" in line and "utility" in line and "army" in line for line in report.splitlines())
    example = read(root / "remote/examples/crafted_defenses.json")
    for item in example["items"]:
        (folder / (item["image"] + ".imageset")).symlink_to(folder / "hot_candle.imageset")
    path = app / "json/progress_sections.json"
    progress = read(path)
    next(s for s in progress["sections"] if s["id"] == "crafted_defenses")["groups"].append(example)
    assert all(item["name"] != "Test Item" for item in progress["equipment"])
    progress["equipment"].insert(0, dict(name="Test Item", hero="Barbarian King", rarity="epic2"))
    path.write_text(json.dumps(progress))
    synchronize(temp)
    assert synchronize(temp, check=True)[0] == []
    source_text = (source / "ContentView/ProgressView.swift").read_text()
    catalog = source_text[source_text.index("enum ProgressCatalog {"):source_text.index("enum ProgressDisplaySettings {")]
    harness = temp / "main.swift"
    harness.write_text("""import Foundation
enum DataService {
    static func candidateFolderURLs(named folder: String) -> [URL] {
        let root = GameFiles.current.json!
        return [folder == "json" ? root : root.appendingPathComponent(folder)]
    }
}
""" + catalog + (Path(__file__).parent / "checks.swift").read_text())
    exe = temp / "checks"
    subprocess.run(["xcrun", "swiftc", "-parse-as-library",
                    *[str(source / (name + ".swift")) for name in
                      ("Models", "GameFiles", "GameCatalog", "GameCatalogSync", "UpgradePresentationCatalog")],
                    str(harness), "-o", str(exe)], check=True)
    subprocess.run([str(exe), str(root), str(temp)], check=True)
