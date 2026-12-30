#!/usr/bin/env python3
"""Snapshot the readable files of Transport Fever 3. Reads the install, writes only the snapshot repo:
~/Workspace/tv3-game-files, or TF3_SNAPSHOT_DIR. That repo is private: the files are the publisher's.

python3 -I scripts/snapshot_game.py            regenerate files/, MANIFEST.tsv and SNAPSHOT.md
python3 -I scripts/snapshot_game.py --commit   the same, then commit and tag build-<buildid>
"""
import gettext, hashlib, io, json, os, re, shutil, subprocess, sys, time, zipfile
from multiprocessing.pool import ThreadPool
from pathlib import Path

STEAM = Path.home() / "Library/Application Support/Steam"
GAME = STEAM / "steamapps/common/Transport Fever 3"
APP_MANIFEST = STEAM / "steamapps/appmanifest_3493540.acf"
REPO = Path(os.environ.get("TF3_SNAPSHOT_DIR") or Path.home() / "Workspace/tv3-game-files")
OUT = REPO / "files"

TEXT = {".lua", ".tl", ".mdl", ".mtl", ".json", ".txt", ".py", ".sh", ".command",
        ".glsl", ".vs", ".fs", ".gs", ".tesc", ".tese", ".cook"}
TEXT_NAMES = {"README"}


def mo_to_text(data):
    """One JSON [key, translation] pair per line, sorted."""
    catalog = gettext.GNUTranslations(io.BytesIO(data))._catalog
    rows = (json.dumps([k, v], ensure_ascii=False) for k, v in catalog.items())
    return ("\n".join(sorted(rows)) + "\n").encode()


def take(name, data):
    """Store a readable file and return None, or return its manifest row."""
    base = name.rsplit("/", 1)[-1]
    ext = os.path.splitext(base)[1].lower()
    row = (name, len(data), hashlib.sha256(data).hexdigest())
    if ext == ".mo":
        name, data, keep = name + ".txt", mo_to_text(data), False
    elif (ext in TEXT or base in TEXT_NAMES) and b"\0" not in data:
        keep = True
    else:
        return row
    target = OUT / name
    target.parent.mkdir(parents=True, exist_ok=True)
    with open(target, "xb") as f:  # fails on names differing only in case
        f.write(data)
    return None if keep else row


def process(path):
    rel = path.relative_to(GAME).as_posix()
    if path.is_symlink():
        return [(rel, 0, "symlink -> " + os.readlink(path))]
    if path.suffix.lower() != ".zip":
        return [take(rel, path.read_bytes())]
    with zipfile.ZipFile(path) as z:
        rows = []
        for info in z.infolist():
            if info.is_dir():
                continue
            assert ".." not in info.filename.split("/") and not info.filename.startswith("/")
            rows.append(take(f"{rel}/{info.filename}", z.read(info)))
        return rows


def game_version(updated):
    """The build number the game logged, if it has run since Steam updated it."""
    for log in STEAM.glob("userdata/*/3493540/local/crash_dump/stdout.txt"):
        if log.stat().st_mtime > updated:
            found = re.search(r"Starting up build version: (\d+)", log.read_text(errors="replace"))
            if found:
                return found.group(1)
    return "not known (game not run since the update)"


def git(*args, check=True):
    return subprocess.run(["git", "-C", str(REPO), *args], check=check, stdout=subprocess.DEVNULL).returncode


def main():
    acf = APP_MANIFEST.read_text()
    build = re.search(r'"buildid"\s+"(\d+)"', acf).group(1)
    updated = int(re.search(r'"lastupdated"\s+"(\d+)"', acf).group(1))

    shutil.rmtree(OUT, ignore_errors=True)
    paths = [Path(r) / n for r, dirs, names in os.walk(GAME) for n in names]
    paths += [Path(r) / d for r, dirs, _ in os.walk(GAME) for d in dirs if (Path(r) / d).is_symlink()]
    with ThreadPool(4) as pool:
        rows = [row for result in pool.imap_unordered(process, paths) for row in result if row]

    with open(REPO / "MANIFEST.tsv", "w") as f:
        f.write("path\tsize\tsha256\n")
        f.writelines(f"{p}\t{s}\t{h}\n" for p, s, h in sorted(rows))

    stored = [p for p in OUT.rglob("*") if p.is_file()]
    (REPO / "SNAPSHOT.md").write_text(f"""# Transport Fever 3 snapshot

- Steam build ID: {build}
- Game version (from the game's log): {game_version(updated)}
- Installed by Steam: {time.strftime("%Y-%m-%d", time.localtime(updated))}
- Stored: {len(stored)} files, {sum(p.stat().st_size for p in stored)} bytes
- Left out: {len(rows)} entries, {sum(s for _, s, _ in rows)} bytes (see MANIFEST.tsv)

Private copy of the publisher's files. No remote; never push.

## Rules

- `files/` mirrors the install's paths. A zip archive appears as a directory with the
  archive's name, holding its members.
- Included, byte for byte: {" ".join(sorted(TEXT))} and {" ".join(sorted(TEXT_NAMES))},
  unless the file contains a NUL byte.
- Localisation `.mo` files are binary; each is decoded to `<name>.mo.txt`.
- Everything else is left out and listed in `MANIFEST.tsv` with size and SHA-256, including
  mesh (`.msh`, `.msh.blob`) and animation (`.ani`) data, textures, audio, fonts, saves
  and executables.

Next snapshot: `just snapshot-game` in the tv3-mods repository.
""")

    if "--commit" in sys.argv:
        git("add", "-A", "-f", "--", ".gitattributes", "files", "MANIFEST.tsv", "SNAPSHOT.md")
        # A repeat run on one build commits only what differs and leaves the tag where it is.
        if git("diff", "--cached", "--quiet", check=False):
            git("commit", "-q", "-m", f"Snapshot of Transport Fever 3 build {build}")
        if git("rev-parse", "-q", "--verify", f"refs/tags/build-{build}", check=False):
            git("tag", f"build-{build}")


if __name__ == "__main__":
    main()
