#!/usr/bin/env python3
"""Resolve the transitive closure of packages that must be mirrored to
install the given root package(s) from a Debian Packages file.

Only follows Depends/Pre-Depends edges that land on a package *present in
this same repo* - packages satisfied elsewhere (e.g. Ubuntu's own archive,
like dctrl-tools or debconf) are left for apt to fetch normally. This way
the mirror doesn't need a hardcoded package list: if a future salt-minion
release grows a new same-repo dependency, it gets picked up automatically
instead of failing at install time with a missing .deb.
"""
import re
import subprocess
import sys

FIELD_RE = {
    "name": re.compile(r"^Package: (.+)$", re.M),
    "version": re.compile(r"^Version: (.+)$", re.M),
    "filename": re.compile(r"^Filename: (.+)$", re.M),
}
DEPENDS_RE = re.compile(r"^(?:Depends|Pre-Depends): (.+)$", re.M)


def parse_packages(path):
    text = open(path, encoding="utf-8", errors="replace").read()
    entries = {}
    for block in text.split("\n\n"):
        block = block.strip("\n")
        if not block:
            continue
        m_name = FIELD_RE["name"].search(block)
        m_ver = FIELD_RE["version"].search(block)
        m_file = FIELD_RE["filename"].search(block)
        if not (m_name and m_ver and m_file):
            continue
        depends = ", ".join(m.group(1) for m in DEPENDS_RE.finditer(block))
        entries.setdefault(m_name.group(1).strip(), []).append(
            (m_ver.group(1).strip(), m_file.group(1).strip(), depends)
        )
    return entries


def version_gt(a, b):
    return subprocess.run(["dpkg", "--compare-versions", a, "gt", b]).returncode == 0


def latest(entries, name):
    candidates = entries.get(name)
    if not candidates:
        return None
    best = candidates[0]
    for candidate in candidates[1:]:
        if version_gt(candidate[0], best[0]):
            best = candidate
    return best


def dep_names(depends_str):
    names = []
    for group in depends_str.split(","):
        group = group.strip()
        if not group:
            continue
        for alt in group.split("|"):
            m = re.match(r"\s*([A-Za-z0-9.+\-]+)", alt.strip())
            if m:
                names.append(m.group(1))
    return names


def main():
    if len(sys.argv) != 3:
        sys.exit("usage: resolve_salt_deps.py <Packages-file> <comma-separated-root-packages>")
    packages_file, roots_csv = sys.argv[1], sys.argv[2]
    entries = parse_packages(packages_file)
    roots = [r for r in roots_csv.split(",") if r]

    resolved = {}
    queue = list(roots)
    missing_roots = []
    while queue:
        name = queue.pop(0)
        if name in resolved:
            continue
        best = latest(entries, name)
        if best is None:
            if name in roots:
                missing_roots.append(name)
            continue  # not in this repo - assumed satisfiable from the OS archive
        resolved[name] = best
        queue.extend(dep_names(best[2]))

    if missing_roots:
        sys.exit(f"root package(s) not found in repo: {missing_roots}")

    for name in sorted(resolved):
        version, filename, _ = resolved[name]
        print(f"{name}={version}={filename}")


if __name__ == "__main__":
    main()
