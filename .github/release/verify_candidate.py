#!/usr/bin/env python3
"""Structural/metadata gate for a candidate directory.
Caller chooses checker provenance. In validation both checkouts are the same
pushed revision: this is a self-gate, not an independent trust boundary.
Release workflows must separately pin/review the checker revision they use.
Any failure -> exit 1. Usage: verify_candidate.py --dir DIR --sha FULL_SHA --version V
"""
import argparse, hashlib, json, re, sys, zipfile
from pathlib import Path

ASSET = "StartApp-win-x64.zip"
VERSION_RE = re.compile(r"[0-9]+\.[0-9]+\.[0-9]+-proto\.[0-9]+")
SHA_RE = re.compile(r"[0-9a-f]{40}")
INSTALLER_RE = re.compile(r"CTW-Launcher-Setup-([0-9]+\.[0-9]+\.[0-9]+.*)\.exe")
ZIP_COPY = "CTW-Launcher-win-x64.zip"

def check_installer(d, mf, version, need):
    """Installer checks. The installer is optional for old candidates; when the manifest
    or the directory names one, every check applies."""
    files = sorted(x for x in d.glob("CTW-Launcher-Setup-*.exe"))
    entry = mf.get("installer")
    if not files and entry is None:
        return
    need(len(files) == 1 and entry is not None, "installer file and manifest installer entry must both exist, exactly one installer")
    if len(files) != 1 or not isinstance(entry, dict): return
    f = files[0]
    m = INSTALLER_RE.fullmatch(f.name)
    need(m is not None, "installer name must match CTW-Launcher-Setup-X.Y.Z*.exe")
    need(m is not None and m.group(1) == version, "installer version != manifest version")
    data = f.read_bytes()
    real = hashlib.sha256(data).hexdigest()
    need(len(data) > 0 and data[:2] == b"MZ", "installer is empty or not a Windows executable (MZ)")
    sums = Path(str(f) + ".sha256")
    need(sums.is_file(), "missing installer .sha256")
    if sums.is_file():
        parts = sums.read_text(encoding="ascii", errors="replace").split()
        need(len(parts) == 2 and parts[0].lower() == real and parts[1].lstrip("*") == f.name, "installer sha256 file does not match installer")
    need(entry.get("name") == f.name, "manifest installer name wrong")
    need(entry.get("sha256") == real, "manifest installer sha256 wrong")
    need(type(entry.get("size")) is int and entry.get("size") == len(data), "manifest installer size wrong")

def check_zip_copy(d, real, need):
    c = d / ZIP_COPY
    if not c.exists() and not (d / (ZIP_COPY + ".sha256")).exists():
        return
    need(c.is_file(), f"missing {ZIP_COPY}")
    if c.is_file():
        need(hashlib.sha256(c.read_bytes()).hexdigest() == real, f"{ZIP_COPY} differs from {ASSET}")
        s = d / (ZIP_COPY + ".sha256")
        need(s.is_file(), f"missing {ZIP_COPY}.sha256")
        if s.is_file():
            parts = s.read_text(encoding="ascii", errors="replace").split()
            need(len(parts) == 2 and parts[0].lower() == real and parts[1].lstrip("*") == ZIP_COPY, f"{ZIP_COPY}.sha256 wrong")

def fields(text, key):
    return re.findall(rf"^{re.escape(key)}:[ \t]*(.*?)[ \t]*$", text, re.M)

def single(text, key, errs):
    v = fields(text, key)
    if len(v) != 1:
        errs.append(f"BUILDINFO must have exactly one '{key}:' line (found {len(v)})"); return None
    if v[0] == "":
        errs.append(f"BUILDINFO '{key}:' is empty"); return None
    return v[0]

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--layout", choices=["legacy", "portable"], default="legacy");
    ap.add_argument("--dir", required=True); ap.add_argument("--sha", required=True); ap.add_argument("--version", required=True)
    a = ap.parse_args()
    d = Path(a.dir); errs = []
    def need(c, m):
        if not c: errs.append(m)
    need(SHA_RE.fullmatch(a.sha) is not None, "--sha must be a full 40-char lowercase sha")
    need(VERSION_RE.fullmatch(a.version) is not None, "--version must look like 0.1.0-proto.1")
    for n in (ASSET, ASSET + ".sha256", "BUILDINFO.txt", "manifest.json"):
        need((d / n).is_file(), f"missing {n}")
    if errs: return fail(errs)

    real = hashlib.sha256((d / ASSET).read_bytes()).hexdigest()
    parts = (d / (ASSET + ".sha256")).read_text(encoding="ascii", errors="replace").split()
    need(len(parts) == 2, "sha256 file must be '<hash> <filename>'")
    if len(parts) == 2:
        need(parts[0].lower() == real, "sha256 file hash does not match ZIP bytes")
        need(parts[1].lstrip("*") == ASSET, "sha256 file names a different file")

    bi = (d / "BUILDINFO.txt").read_text(encoding="utf-8-sig")
    need(single(bi, "commit", errs) == a.sha, "BUILDINFO commit != requested sha")
    need(single(bi, "version", errs) == a.version, "BUILDINFO version != requested version")
    need(single(bi, "sha256", errs) == real, "BUILDINFO sha256 != real ZIP hash")

    try: mf = json.loads((d / "manifest.json").read_text(encoding="utf-8"))
    except Exception as e: return fail(errs + [f"manifest.json unreadable: {e}"])
    need(isinstance(mf, dict), "manifest must be an object")
    if not isinstance(mf, dict): return fail(errs)
    exp = {"schema": 1, "commit": a.sha, "sha256": real, "asset": ASSET, "version": a.version,
           "channel": "prototype", "prerelease": True, "size": (d / ASSET).stat().st_size, "unit_tests": "passed"}
    for k, v in exp.items():
        need(mf.get(k) == v and type(mf.get(k)) is type(v), f"manifest {k} wrong or missing")
    need(mf.get("ui_gate") in ("not-gated", "failed", "passed"), "manifest ui_gate must be 'not-gated', 'failed' or 'passed'")

    check_installer(d, mf, a.version, need)
    check_zip_copy(d, real, need)
    with zipfile.ZipFile(d / ASSET) as z:
        names = z.namelist()
        need(len(names) == len(set(names)), "ZIP has duplicate entries")
        prefix = "App/" if a.layout == "portable" else ""
        for name in names:
            need(not name.startswith(("/", "\\")) and "\\" not in name and ":" not in name and ".." not in name.split("/"), "ZIP contains unsafe path")
        for n in (prefix + "PROTOTYPE-NOTICE.txt", prefix + "KNOWN-LIMITS.txt"):
            need(n in names, f"ZIP lacks {n}")
        if prefix + "PROTOTYPE-NOTICE.txt" in names:
            t = z.read(prefix + "PROTOTYPE-NOTICE.txt").decode("utf-8-sig")
            need(a.sha in t and a.version in t, "notice must name both sha and version")
        if a.layout == "portable":
            required_root = {"CTW-Launcher.exe", "START-HERE.txt"}
            # Optional helper is copied by the icon feature's packager, never executed here.
            # Keep older portable-v1 archives valid; allow this exact root filename only.
            allowed_root = required_root | {"Create-DesktopShortcut.ps1"}
            root = {n for n in names if "/" not in n}
            need(required_root <= root <= allowed_root, "portable root must contain CTW-Launcher.exe and START-HERE.txt, with only optional Create-DesktopShortcut.ps1")
            need("App/StartApp.App.exe" in names, "portable ZIP lacks actual app under App/")
            need(all(n in allowed_root or n.startswith("App/") for n in names), "unexpected portable ZIP entry")
            need(mf.get("layout") == "portable-v1", "portable manifest layout missing")
        else:
            need(sum(n == "StartApp.App.exe" for n in names) == 1, "ZIP must contain StartApp.App.exe at its root")
    return fail(errs) if errs else ok(real)

def fail(errs):
    for e in errs: print("FAIL:", e)
    return 1
def ok(h):
    print("OK: candidate verified, sha256", h); return 0
if __name__ == "__main__": sys.exit(main())
