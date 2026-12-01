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
ALIAS = "CTW-Launcher-win-x64.zip"  # optional byte-identical copy; ASSET stays canonical
VERSION_RE = re.compile(r"[0-9]+\.[0-9]+\.[0-9]+-proto\.[0-9]+")
SHA_RE = re.compile(r"[0-9a-f]{40}")

def fields(text, key):
    return re.findall(rf"^{re.escape(key)}:[ \t]*(.*?)[ \t]*$", text, re.M)

def single(text, key, errs):
    v = fields(text, key)
    if len(v) != 1:
        errs.append(f"BUILDINFO must have exactly one '{key}:' line (found {len(v)})"); return None
    if v[0] == "":
        errs.append(f"BUILDINFO '{key}:' is empty"); return None
    return v[0]

def alias_errors(d):
    """The CTW-named copy is optional. When present it must be byte-identical to the canonical ZIP
    and carry its own matching .sha256 file."""
    a, an = d / ALIAS, d / (ALIAS + ".sha256")
    if not a.exists() and not an.exists(): return []
    if not (a.is_file() and an.is_file()): return [f"{ALIAS} and {ALIAS}.sha256 must both exist"]
    errs = []
    if a.read_bytes() != (d / ASSET).read_bytes(): errs.append(f"{ALIAS} is not byte-identical to {ASSET}")
    parts = an.read_text(encoding="ascii", errors="replace").split()
    if len(parts) != 2 or parts[0].lower() != hashlib.sha256(a.read_bytes()).hexdigest() or parts[1].lstrip("*") != ALIAS:
        errs.append(f"{ALIAS}.sha256 does not match {ALIAS}")
    return errs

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
    errs.extend(alias_errors(d))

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
            launcher_names = {"CTW-Launcher.exe", "Start-app.exe"}  # new name; old name stays valid for older archives
            root_files = {n for n in names if "/" not in n}
            need(len(root_files & launcher_names) == 1, "portable root must contain exactly one of CTW-Launcher.exe or Start-app.exe")
            required_root = {"START-HERE.txt"} | (root_files & launcher_names)
            # Optional helper is copied by the icon feature's packager, never executed here.
            # Keep older portable-v1 archives valid; allow this exact root filename only.
            allowed_root = required_root | {"Create-DesktopShortcut.ps1"}
            root = {n for n in names if "/" not in n}
            need(required_root <= root <= allowed_root, "portable root must contain the launcher (CTW-Launcher.exe or Start-app.exe) and START-HERE.txt, with only optional Create-DesktopShortcut.ps1")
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
