#!/usr/bin/env python3
"""Write manifest.json next to the ZIP. No URL inside: URLs come from the published release only."""
import argparse, hashlib, json, re
from pathlib import Path
ap = argparse.ArgumentParser()
ap.add_argument("--layout", choices=["legacy", "portable"], default="legacy");
ap.add_argument("--dir", required=True); ap.add_argument("--sha", required=True); ap.add_argument("--version", required=True)
ap.add_argument("--ui-gate", default="not-gated", choices=["passed", "failed", "not-gated"])
a = ap.parse_args()
z = Path(a.dir) / "StartApp-win-x64.zip"
m = {"schema": 1, "version": a.version, "channel": "beta" if "-beta." in a.version else "prototype", "prerelease": True,
     "commit": a.sha, "asset": z.name, "size": z.stat().st_size,
     "sha256": hashlib.sha256(z.read_bytes()).hexdigest(),
     "unit_tests": "passed",      # package job runs only after the tests job succeeded on this sha
     "ui_gate": a.ui_gate}        # "passed" only when the ui-gate job of the SAME run succeeded for this sha; default fails safe
if a.layout == "portable": m["layout"] = "portable-v1"
# Optional installer entry. The portable-v1 fields above are unchanged; the installer is additive.
INSTALLER_RE = re.compile(r"CTW-Launcher-Setup-[0-9]+\.[0-9]+\.[0-9]+.*\.exe")
inst = sorted(x for x in Path(a.dir).glob("CTW-Launcher-Setup-*.exe") if INSTALLER_RE.fullmatch(x.name))
if len(inst) > 1: raise SystemExit("more than one installer in " + a.dir)
if inst:
    f = inst[0]; digest = hashlib.sha256(f.read_bytes()).hexdigest()
    sums = Path(str(f) + ".sha256")
    if not sums.is_file(): raise SystemExit("installer checksum file missing")
    parts = sums.read_text(encoding="ascii").split()
    if len(parts) != 2 or parts[0].lower() != digest or parts[1].lstrip("*") != f.name:
        raise SystemExit("installer checksum file does not match the installer")
    m["installer"] = {"name": f.name, "size": f.stat().st_size, "sha256": digest}
(Path(a.dir) / "manifest.json").write_text(json.dumps(m, indent=2) + "\n", encoding="utf-8")
print(json.dumps(m))
