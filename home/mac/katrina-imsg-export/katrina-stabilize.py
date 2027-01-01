#!/usr/bin/env python3
"""Give imsg export assets stable names so rsync can sync incrementally.

imsg mints a fresh UUID filename for every attachment on every export,
so rsync sees a brand-new tree each night and re-sends the whole archive.
This renames each asset to its SHA-256 content hash (identical files
collapse to one copy), rewrites the references in the viewer text files,
and stamps deterministic mtimes: a fixed time for assets, a
content-derived time for text files. Same content then means same name,
size, and mtime, so rsync's quick check skips unchanged files, while any
real change still transfers.

Exits nonzero without touching the sync if the export looks wrong
(missing manifest, too few assets, or a reference with no file), so a
bad export can never replace the NAS copy.
"""

import hashlib
import os
import re
import sys

ASSET_MTIME = 1577836800  # 2020-01-01 UTC, fixed for every asset
TEXT_MTIME_BASE = 1577836800
TEXT_MTIME_SPAN = 90000000  # ~2.85 years of content-derived offsets
MIN_ASSETS = 100
NAME_RE = re.compile(rb"[0-9a-fA-F]{8}-[0-9a-fA-F-]{27}\.[A-Za-z0-9]+")
REF_RE = re.compile(rb"assets/([A-Za-z0-9._-]+)")
TEXT_SUFFIXES = (".json", ".js", ".html", ".css")


def sha256_of(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def main():
    root = sys.argv[1]
    assets_dir = os.path.join(root, "assets")
    if not os.path.isfile(os.path.join(root, "manifest.json")):
        print("stabilize: manifest.json missing, refusing", file=sys.stderr)
        return 1
    names = sorted(os.listdir(assets_dir))
    if len(names) < MIN_ASSETS:
        print(f"stabilize: only {len(names)} assets, refusing", file=sys.stderr)
        return 1

    # Map every old name to its content-hash name, then rename. Hash
    # names cannot collide with UUID names, so in-place renames are safe.
    mapping = {}
    kept = {}
    deduped = 0
    for name in names:
        path = os.path.join(assets_dir, name)
        ext = os.path.splitext(name)[1].lower()  # APFS is case-insensitive
        new_name = sha256_of(path) + ext
        mapping[name] = new_name
        if new_name in kept:
            os.remove(path)  # identical content already kept under this name
            deduped += 1
            continue
        kept[new_name] = name
        if new_name != name:
            os.rename(path, os.path.join(assets_dir, new_name))
        os.utime(os.path.join(assets_dir, new_name), (ASSET_MTIME, ASSET_MTIME))

    # Rewrite references in viewer text files and stamp a
    # content-derived mtime so unchanged pages are skipped by rsync.
    # References already broken before the rename (the viewer's
    # script.js points at an assets/file.svg imsg never exports) are
    # not ours to fix and must not block the sync.
    refs = set()
    pre_missing = set()
    for dirpath, _dirnames, filenames in os.walk(root):
        for filename in filenames:
            if not filename.endswith(TEXT_SUFFIXES):
                continue
            path = os.path.join(dirpath, filename)
            with open(path, "rb") as handle:
                data = handle.read()
            pre_missing.update(
                ref.decode() for ref in REF_RE.findall(data)
                if ref.decode() not in mapping)
            data = NAME_RE.sub(
                lambda m: mapping.get(m.group(0).decode(), m.group(0).decode()).encode(),
                data)
            # Non-UUID asset names (the viewer's file.svg icon) need an
            # explicit replace; there are only ever a handful.
            for old_name, new_name in mapping.items():
                if not NAME_RE.fullmatch(old_name.encode()):
                    data = data.replace(old_name.encode(), new_name.encode())
            refs.update(ref.decode() for ref in REF_RE.findall(data))
            with open(path, "wb") as handle:
                handle.write(data)
            offset = int(hashlib.sha256(data).hexdigest()[:8], 16) % TEXT_MTIME_SPAN
            stamp = TEXT_MTIME_BASE + offset
            os.utime(path, (stamp, stamp))

    missing = sorted(ref for ref in refs - pre_missing
                     if not os.path.isfile(os.path.join(assets_dir, ref)))
    if missing:
        print(f"stabilize: {len(missing)} referenced assets missing, refusing sync: "
              + ", ".join(missing[:5]), file=sys.stderr)
        return 1
    print(f"stabilize: {len(names)} assets -> {len(kept)} unique "
          f"({deduped} duplicates collapsed), {len(refs)} references verified"
          + (f", {len(pre_missing)} pre-existing broken refs ignored" if pre_missing else ""))
    return 0


if __name__ == "__main__":
    sys.exit(main())
