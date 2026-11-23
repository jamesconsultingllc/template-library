"""Validate changed-file evidence and union Coverlet line hits across targets."""

import os
from pathlib import Path
import subprocess
import sys
import xml.etree.ElementTree as ET


def merge(changed, reports):
    root = Path.cwd()
    hits = {path: {} for path in changed}
    for report in reports:
        data = ET.parse(report)
        sources = [Path(s.text) for s in data.findall("./sources/source") if s.text]
        for cls in data.findall("./packages/package/classes/class"):
            name = Path(cls.attrib["filename"].replace("\\", "/"))
            candidates = {(source / name).resolve() for source in sources or [root]}
            matches = {p.relative_to(root).as_posix() for p in candidates
                       if p.is_relative_to(root) and p.is_file()}
            if not matches.intersection(changed):
                continue
            if len(matches) != 1:
                raise SystemExit(f"Ambiguous Cobertura source: {str(name)!r}")
            lines = hits[matches.pop()]
            for line in cls.findall("./lines/line"):
                number = int(line.attrib["number"])
                lines[number] = lines.get(number, False) or int(line.attrib["hits"]) > 0

    missing = [path for path, lines in hits.items() if not lines]
    if missing:
        attrs = subprocess.run(
            ["git", "check-attr", "--cached", "-z", "--stdin", "coverage-non-instrumentable"],
            input=b"".join(os.fsencode(path) + b"\0" for path in missing),
            stdout=subprocess.PIPE, check=True,
        ).stdout.rstrip(b"\0").split(b"\0")
        for path, _, value in zip(attrs[::3], attrs[1::3], attrs[2::3], strict=True):
            if value != b"set":
                raise SystemExit(f"No coverage lines for changed file {os.fsdecode(path)!r}. "
                                 "Check test project references and Coverlet collection.")
    return hits


def main():
    changed = {os.fsdecode(p) for p in sys.stdin.buffer.read().split(b"\0") if p}
    coverage = ET.Element("coverage")
    package = ET.SubElement(ET.SubElement(coverage, "packages"), "package")
    classes = ET.SubElement(package, "classes")
    for filename, hits in merge(changed, sys.argv[2:]).items():
        cls = ET.SubElement(classes, "class", filename=filename)
        lines = ET.SubElement(cls, "lines")
        for number, hit in sorted(hits.items()):
            ET.SubElement(lines, "line", number=str(number), hits=str(int(hit)))
    ET.ElementTree(coverage).write(sys.argv[1], encoding="utf-8", xml_declaration=True)


if __name__ == "__main__":
    main()
