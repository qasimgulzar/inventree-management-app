#!/usr/bin/env python3
"""Generate assets/kicad/kicad_libraries.json.gz from the public KiCad libraries.

Symbol metadata comes from every library in the kicad-symbols repo; footprint
metadata comes from every library in kicad-footprints. Only names, descriptions,
keywords and footprint filters are stored - no graphics. The JSON is gzipped
(~10 MB of metadata shrinks to well under 1 MB).

Device symbols whose name is `R`, `R_*`, `C` or `C_*` are tagged as
resistor/capacitor; every other symbol is tagged `other`. The app uses the tags
to filter the Symbol/Footprint pickers: Resistor and Capacitor list only their
own parts, while Other lists everything else.

Run this manually when refreshing the dataset. The generated file is committed,
so normal builds need neither Python nor network access.
"""

from __future__ import annotations

import argparse
import datetime
import gzip
import json
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile

SYMBOLS_REPO = "https://gitlab.com/kicad/libraries/kicad-symbols.git"
FOOTPRINTS_REPO = "https://gitlab.com/kicad/libraries/kicad-footprints.git"

RESISTOR_NAME = re.compile(r"^(R|R_.*)$")
CAPACITOR_NAME = re.compile(r"^(C|C_.*)$")

STRING = r'"((?:[^"\\]|\\.)*)"'
TOP_LEVEL_SYMBOL = re.compile(r"\(symbol\s+" + STRING)


def unescape(value: str) -> str:
    return re.sub(r"\\(.)", r"\1", value)


def property_value(text: str, name: str) -> str | None:
    match = re.search(r'\(property\s+"' + re.escape(name) + r'"\s+' + STRING, text)
    return unescape(match.group(1)) if match else None


def clone(url: str, prefix: str) -> pathlib.Path:
    target = pathlib.Path(tempfile.mkdtemp(prefix=prefix))
    subprocess.run(
        ["git", "clone", "--depth", "1", url, str(target)],
        check=True,
    )
    return target


def classify(library: str, name: str) -> str:
    if library == "Device":
        if RESISTOR_NAME.match(name):
            return "resistor"
        if CAPACITOR_NAME.match(name):
            return "capacitor"
    return "other"


def load_symbols(repo: pathlib.Path) -> list[dict]:
    symbols = []
    for directory in sorted(repo.glob("*.kicad_symdir")):
        library = directory.name[: -len(".kicad_symdir")]
        for path in sorted(directory.glob("*.kicad_sym")):
            text = path.read_text(encoding="utf-8", errors="replace")
            match = TOP_LEVEL_SYMBOL.search(text)
            if not match:
                print(f"warning: cannot parse {path}", file=sys.stderr)
                continue
            name = unescape(match.group(1))
            symbols.append(
                {
                    "library": library,
                    "name": name,
                    "type": classify(library, name),
                    "description": property_value(text, "Description") or "",
                    "keywords": property_value(text, "ki_keywords") or "",
                    "fpFilters": (property_value(text, "ki_fp_filters") or "").split(),
                }
            )
    if not symbols:
        raise SystemExit("no symbols found")
    return symbols


def load_footprints(repo: pathlib.Path) -> list[dict]:
    footprints = []
    for directory in sorted(repo.glob("*.pretty")):
        library = directory.name[: -len(".pretty")]
        for path in sorted(directory.glob("*.kicad_mod")):
            text = path.read_text(encoding="utf-8", errors="replace")
            name_match = re.match(r"\(footprint\s+" + STRING, text)
            if not name_match:
                print(f"warning: cannot parse {path.name}", file=sys.stderr)
                continue
            descr = re.search(r"\(descr\s+" + STRING + r"\)", text)
            tags = re.search(r"\(tags\s+" + STRING + r"\)", text)
            footprints.append(
                {
                    "library": library,
                    "name": unescape(name_match.group(1)),
                    "description": unescape(descr.group(1)) if descr else "",
                    "tags": unescape(tags.group(1)) if tags else "",
                }
            )
    if not footprints:
        raise SystemExit("no footprints found")
    return footprints


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--symbols-dir",
        type=pathlib.Path,
        help="Existing kicad-symbols checkout (skips cloning)",
    )
    parser.add_argument(
        "--footprints-dir",
        type=pathlib.Path,
        help="Existing kicad-footprints checkout (skips cloning)",
    )
    parser.add_argument(
        "--out",
        type=pathlib.Path,
        default=pathlib.Path(__file__).resolve().parents[1]
        / "assets"
        / "kicad"
        / "kicad_libraries.json.gz",
    )
    args = parser.parse_args()

    temporary: list[pathlib.Path] = []
    try:
        symbols_dir = args.symbols_dir
        if symbols_dir is None:
            symbols_dir = clone(SYMBOLS_REPO, "kicad-symbols-")
            temporary.append(symbols_dir)
        footprints_dir = args.footprints_dir
        if footprints_dir is None:
            footprints_dir = clone(FOOTPRINTS_REPO, "kicad-footprints-")
            temporary.append(footprints_dir)

        symbols = load_symbols(symbols_dir)
        footprints = load_footprints(footprints_dir)
    finally:
        for path in temporary:
            shutil.rmtree(path, ignore_errors=True)

    dataset = {
        "source": "https://gitlab.com/kicad/libraries",
        "license": "CC-BY-SA 4.0 with exception (KiCad libraries)",
        "generatedAt": datetime.date.today().isoformat(),
        "symbols": symbols,
        "footprints": footprints,
    }
    blob = json.dumps(
        dataset, ensure_ascii=False, separators=(",", ":")
    ).encode("utf-8")

    args.out.parent.mkdir(parents=True, exist_ok=True)
    with open(args.out, "wb") as handle:
        with gzip.GzipFile(fileobj=handle, mode="wb", compresslevel=9, mtime=0) as gz:
            gz.write(blob)

    resistor = sum(1 for s in symbols if s["type"] == "resistor")
    capacitor = sum(1 for s in symbols if s["type"] == "capacitor")
    print(
        f"wrote {args.out} - {len(symbols)} symbols "
        f"({resistor} resistor, {capacitor} capacitor), "
        f"{len(footprints)} footprints, "
        f"{len(blob)} bytes raw, {args.out.stat().st_size} bytes gzip"
    )


if __name__ == "__main__":
    main()
