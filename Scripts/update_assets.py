#!/usr/bin/env python3
"""Check pinned master data, stage changed assets, and record successful runs."""

import argparse
import base64
from concurrent.futures import ThreadPoolExecutor
import hashlib
import http.client
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
import urllib.request


TABLES = (
    "honors", "honorGroups", "virtualLives", "gachas", "characterProfiles", "gameCharacters", "gameCharacterUnits",
    "events", "eventDeckBonuses", "eventCards", "eventMusics", "cards", "cardRarities", "masterLessons", "cardMysekaiCanvasBonuses", "eventStories",
    "musics", "musicTags", "musicDifficulties", "musicVocals", "outsideCharacters",
    "stamps", "tips", "skills", "releaseConditions", "unitStories", "cardEpisodes", "character2ds",
    "mysekaiFixtures", "mysekaiFixtureMainGenres", "mysekaiFixtureSubGenres", "mysekaiBlueprints",
    "mysekaiBlueprintMysekaiMaterialCosts", "mysekaiMaterials",
    "musicOriginals", "musicAssetVariants", "mysekaiCharacterTalkFixtureCommons",
    "mysekaiCharacterTalkFixtureCommonMysekaiFixtureGroups", "mysekaiCharacterTalkFixtureCommonTweetGroups",
    "mysekaiCharacterTalkTweets",
)
REPOSITORIES = {
    locale: f"Sekai-World/sekai-master-db{suffix}-diff"
    for locale, suffix in (("jp", ""), ("en", "-en"), ("tc", "-tc"), ("cn", "-cn"), ("kr", "-kr"))
}
ASSETS = ("honor", "virtual_live", "gacha", "character", "event", "card", "song", "sticker", "comic", "skill", "release_condition", "fixture", "episode")
MUSIC_META = "shared/music_metas.json"
PUBLISHED_SONG = "shared/published_song.proto"
EXTERNAL_SOURCES = {MUSIC_META: "https://storage.sekai.best/sekai-best-assets/music_metas.json"}
STATE_VERSION = 3


def read_json(path):
    return json.loads(Path(path).read_text())


def write_json(path, value):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, sort_keys=True, indent=2) + "\n")


def fetch(url, *, api=False):
    headers = {"User-Agent": "JSON2Proto-asset-update"}
    if api:
        headers["Accept"] = "application/vnd.github+json"
        if token := os.environ.get("GH_TOKEN"):
            headers["Authorization"] = f"Bearer {token}"
    with urllib.request.urlopen(urllib.request.Request(url, headers=headers), timeout=120) as response:
        return response.read()


def source_snapshot(locale, *, isolate=False):
    repository = REPOSITORIES[locale]
    base = f"https://api.github.com/repos/{repository}"
    commit = json.loads(fetch(f"{base}/commits/main", api=True))
    tree = json.loads(fetch(f"{base}/git/trees/{commit['commit']['tree']['sha']}", api=True))
    if tree.get("truncated"):
        raise ValueError(f"Incomplete source tree: {repository}")
    blobs = {entry["path"]: entry["sha"] for entry in tree["tree"] if entry["type"] == "blob"}
    files = {}
    for table in TABLES + (("musicArtists",) if locale in ("jp", "en") else ()) + (("musicCategories",) if locale == "jp" else ()):
        name = f"{table}.json"
        if name not in blobs:
            if isolate:
                print(f"::warning::Missing source: {repository}/{name}")
                continue
            raise ValueError(f"Missing source: {repository}/{name}")
        files[name] = blobs[name]
    return {"repository": repository, "commit": commit["sha"], "files": files}


def fingerprint(snapshot):
    # Ignore upstream commits that only change unrelated tables.
    return {
        "version": STATE_VERSION,
        "converter": snapshot["converter"],
        "external": {name: {"url": item["url"], "sha256": item["sha256"]} for name, item in snapshot.get("external", {}).items()},
        "sources": {
            locale: {"repository": source["repository"], "files": dict(source["files"])}
            for locale, source in snapshot["sources"].items()
        },
    }


def file_hash(path):
    if not path.is_file() or path.stat().st_size == 0:
        return None
    digest = hashlib.sha256()
    with path.open("rb") as file:
        for chunk in iter(lambda: file.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def artifact_hashes(directory):
    return {
        f"{name}.aar": file_hash(Path(directory) / f"{name}.aar") for name in ASSETS
    }


def protobuf_hashes(directory):
    return {f"{name}.proto": file_hash(Path(directory) / f"{name}.proto") for name in ASSETS}


def needs_update(snapshot, state, published, *, force=False):
    artifacts = artifact_hashes(published)
    return (
        force or state is None or any(value is None for value in artifacts.values())
        or any((Path(published) / f"{name}.proto").exists() for name in ASSETS)
        or state.get("inputs") != fingerprint(snapshot)
        or state.get("artifacts") != artifacts
    )


def output(name, value):
    value = str(value).lower() if isinstance(value, bool) else str(value)
    print(f"{name}={value}")
    if path := os.environ.get("GITHUB_OUTPUT"):
        with open(path, "a") as file:
            file.write(f"{name}={value}\n")


def external_snapshot(name, url, published):
    try:
        data = fetch(url)
        rows = json.loads(data)
        if not isinstance(rows, list) or not rows:
            raise ValueError("Expected a nonempty external array")
    except (OSError, http.client.HTTPException, ValueError) as error:
        if name != MUSIC_META:
            raise
        print(f"::warning::{url} unavailable ({error}). Reusing published chart statistics from song.aar.")
        # The published archive survives Actions cache eviction. Pin its bytes
        # just like a live download so conversion cannot read a different version.
        with tempfile.TemporaryDirectory() as directory:
            subprocess.run(["aa", "extract", "-i", str(Path(published) / "song.aar"),
                            "-d", directory, "-include-regex", r"^song\.proto$", "-include-type", "f"], check=True)
            data = (Path(directory) / "song.proto").read_bytes()
        if not data:
            raise ValueError("Empty published song.proto")
        name, url = PUBLISHED_SONG, "published/song.aar"
    return name, {"url": url, "sha256": hashlib.sha256(data).hexdigest(), "data": base64.b64encode(data).decode()}


def isolated_source_snapshot(locale):
    try:
        return source_snapshot(locale, isolate=True)
    except (OSError, http.client.HTTPException, ValueError, KeyError, TypeError) as error:
        print(f"::warning::Unavailable region {locale}: {error}")
        return {"repository": REPOSITORIES[locale], "files": {}}


def check(args):
    isolate = getattr(args, "isolate", False)
    with ThreadPoolExecutor(max_workers=5) as pool:
        sources = dict(zip(REPOSITORIES, pool.map(isolated_source_snapshot if isolate else source_snapshot, REPOSITORIES)))
    revision = subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip()
    external = {}
    for name, url in EXTERNAL_SOURCES.items():
        try:
            key, item = external_snapshot(name, url, args.published)
            external[key] = item
        except (OSError, subprocess.CalledProcessError, ValueError) as error:
            if not isolate:
                raise
            print(f"::warning::Unavailable source {name}: {error}")
    snapshot = {"converter": revision, "sources": sources, "external": external}
    write_json(args.snapshot, snapshot)
    try:
        state = read_json(args.state)
        if not isinstance(state, dict):
            state = None
    except (FileNotFoundError, ValueError):
        state = None
    changed = needs_update(snapshot, state, args.published, force=args.force)
    output("changed", changed)
    print("Conversion required." if changed else "Sources, converter and published assets are unchanged; skipping conversion.")


def download_one(source, name, destination):
    # Pin all tables in each region to the commit inspected by check().
    url = f"https://raw.githubusercontent.com/{source['repository']}/{source['commit']}/{name}"
    data = fetch(url)
    blob = hashlib.sha1(f"blob {len(data)}\0".encode() + data).hexdigest()
    if blob != source["files"][name]:
        raise ValueError(f"Source checksum mismatch: {source['repository']}/{name}")
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_bytes(data)


def download_external(name, item, root):
    if name not in EXTERNAL_SOURCES and name != PUBLISHED_SONG:
        raise ValueError(f"Unknown external source: {name}")
    data = base64.b64decode(item["data"], validate=True)
    if hashlib.sha256(data).hexdigest() != item["sha256"]:
        raise ValueError(f"External checksum mismatch: {name}")
    destination = root / name
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_bytes(data)
    if name in (MUSIC_META, PUBLISHED_SONG):
        other = MUSIC_META if name == PUBLISHED_SONG else PUBLISHED_SONG
        (root / other).unlink(missing_ok=True)


def download(args):
    snapshot = read_json(args.snapshot)
    root = Path(args.input)
    isolate = getattr(args, "isolate", False)
    if isolate:
        # A failed fetch must never expose a previous run's table to Swift.
        root.mkdir(parents=True, exist_ok=False)
    with ThreadPoolExecutor(max_workers=5) as pool:
        tasks = {
            pool.submit(download_one, source, name, root / locale / name): root / locale / name
            for locale, source in snapshot["sources"].items() for name in source["files"]
        }
        for name, item in snapshot.get("external", {}).items():
            tasks[pool.submit(download_external, name, item, root)] = root / name
        for task, path in tasks.items():
            try:
                task.result()
            except (OSError, http.client.HTTPException, ValueError, KeyError) as error:
                if not isolate or not path.is_relative_to(root) or ".." in path.parts:
                    raise
                path.unlink(missing_ok=True)
                print(f"::warning::Unable to download {path}: {error}")


def archived_protobuf_hash(archive, name):
    # A cold cache still compares content, not timestamp-bearing archive bytes.
    with tempfile.TemporaryDirectory() as directory:
        try:
            subprocess.run([
                "aa", "extract", "-i", str(archive), "-d", directory,
                "-include-regex", f"^{re.escape(name)}\\.proto$", "-include-type", "f",
            ], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except subprocess.CalledProcessError:
            return None
        return file_hash(Path(directory) / f"{name}.proto")


def prepare_asset(name, generated, published, state):
    binary = generated / f"{name}.proto"
    digest = file_hash(binary)
    if not digest:
        raise ValueError(f"Missing or empty {binary}")
    archive = published / f"{name}.aar"
    current = file_hash(archive)
    previous = None
    if current:
        if current == state.get("artifacts", {}).get(archive.name):
            previous = state.get("protobuf", {}).get(binary.name)
        if not previous:
            previous = archived_protobuf_hash(archive, name)
    changed = digest != previous
    if changed:
        # A compressor failure must leave the published archive intact.
        with tempfile.TemporaryDirectory(dir=published) as directory:
            staged = Path(directory) / archive.name
            subprocess.run(["aa", "archive", "-i", str(binary), "-o", str(staged)], check=True)
            if archived_protobuf_hash(staged, name) != digest:
                raise ValueError(f"Archive verification failed: {archive}")
            staged.replace(archive)
    return changed


def prepare_assets(generated, published, state=None):
    generated, published = Path(generated), Path(published)
    if not all(protobuf_hashes(generated).values()):
        raise ValueError("Conversion did not produce all required nonempty Protobuf files")
    changed = [name for name in ASSETS if prepare_asset(name, generated, published, state or {})]
    remove_legacy_files(published, changed)
    return changed


def remove_legacy_files(published, changed):
    for name in ASSETS:
        legacy = published / f"{name}.proto"
        if legacy.exists():
            legacy.unlink()
            if name not in changed:
                changed.append(name)


def convert_independently(args, state):
    generated, published = Path(args.generated), Path(args.published)
    generated.mkdir(parents=True, exist_ok=False)
    changed, failed = [], []
    for name in ASSETS:
        try:
            # Separate processes also isolate fatal Swift decoding errors.
            subprocess.run([args.converter, str(generated), "--input-folder", args.input, "--asset", name], check=True)
            if prepare_asset(name, generated, published, state or {}):
                changed.append(name)
        except (subprocess.CalledProcessError, OSError, ValueError) as error:
            # Some multi-step conversions write intermediate Protobuf first.
            (generated / f"{name}.proto").unlink(missing_ok=True)
            failed.append(name)
            print(f"::error title={name}.aar::{error}", flush=True)
    # Delay legacy cleanup until every conversion has succeeded.
    if not failed:
        remove_legacy_files(published, changed)
    return changed, failed


def record(args):
    hashes = artifact_hashes(args.published)
    contents = protobuf_hashes(args.generated)
    if any(value is None for value in [*hashes.values(), *contents.values()]):
        raise ValueError("Cannot record success with missing or empty assets")
    if any((Path(args.published) / f"{name}.proto").exists() for name in ASSETS):
        raise ValueError("Raw Protobuf files must not be published")
    write_json(args.state, {"inputs": fingerprint(read_json(args.snapshot)), "artifacts": hashes, "protobuf": contents})


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    check_parser = commands.add_parser("check")
    check_parser.add_argument("--state", required=True)
    check_parser.add_argument("--snapshot", required=True)
    check_parser.add_argument("--published", required=True)
    check_parser.add_argument("--force", action="store_true", default=os.environ.get("FORCE_UPDATE") == "true")
    check_parser.add_argument("--isolate", action="store_true")
    download_parser = commands.add_parser("download")
    download_parser.add_argument("--snapshot", required=True)
    download_parser.add_argument("--input", required=True)
    download_parser.add_argument("--isolate", action="store_true")
    prepare_parser = commands.add_parser("prepare")
    prepare_parser.add_argument("--generated", required=True)
    prepare_parser.add_argument("--published", required=True)
    prepare_parser.add_argument("--state")
    prepare_parser.add_argument("--converter")
    prepare_parser.add_argument("--input")
    record_parser = commands.add_parser("record")
    record_parser.add_argument("--snapshot", required=True)
    record_parser.add_argument("--state", required=True)
    record_parser.add_argument("--published", required=True)
    record_parser.add_argument("--generated", required=True)
    args = parser.parse_args()
    if args.command == "check":
        check(args)
    elif args.command == "download":
        download(args)
    elif args.command == "prepare":
        try:
            state = read_json(args.state) if args.state else None
            if not isinstance(state, dict):
                state = None
        except (FileNotFoundError, ValueError):
            state = None
        if args.converter:
            if not args.input:
                parser.error("--converter requires --input")
            changed, failed = convert_independently(args, state)
            output("failed", ",".join(failed))
        else:
            changed = prepare_assets(args.generated, args.published, state)
        output("changed", bool(changed))
        print("Changed assets: " + (", ".join(changed) or "none"))
    else:
        record(args)


if __name__ == "__main__":
    main()
