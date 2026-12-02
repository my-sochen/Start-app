"""Offline tests for build_beta_descriptor.py. Fixtures only: no network, no gh, no repo writes."""
import base64, copy, hashlib, json, os, sys, tempfile, unittest
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import build_beta_descriptor as b
import pick_release_pointer as pick
import update_pointer as up

GOLDEN = Path(__file__).resolve().parent / "golden" / "approved-beta-notice.golden.json"
NOW = "2026-12-02T09:00:00Z"
VER = "0.2.0-beta.2"
TAG = "v" + VER
NAME = f"CTW-Launcher-Setup-{VER}.exe"
COMMIT = "a" * 40
DATA = b"MZ" + b"installer-bytes" * 4
URL = f"https://github.com/{b.REPO_FIXED}/releases/download/{TAG}/{NAME}"
ASSET = {"id": 22, "name": NAME, "size": len(DATA), "state": "uploaded", "browser_download_url": URL}


def pointer(**kw):
    p = {"schema": 1, "channel": "beta", "layout": "installer-v1", "version": VER, "tag": TAG, "commit": COMMIT,
         "asset": NAME, "url": URL, "sha256": hashlib.sha256(DATA).hexdigest(), "size": len(DATA)}
    p.update(kw)
    return p


def fixture():
    rel = {"id": 11, "draft": False, "prerelease": True, "tag_name": TAG, "published_at": "2026-12-01T08:00:00Z"}
    return {"release_by_tag": {TAG: rel}, "releases": {"11": rel}, "assets": {"22": dict(ASSET)},
            "asset_pages": {"11": [[dict(ASSET), {"id": 23, "name": NAME + ".sha256", "size": 90, "state": "uploaded", "browser_download_url": URL + ".sha256"}]]},
            "tag_refs": {TAG: {"ref": "refs/tags/" + TAG, "object": {"type": "commit", "sha": COMMIT}}},
            "tag_objs": {}, "downloads": {"22": base64.b64encode(DATA).decode()}}


class Run:
    def __init__(self, tc, fx=None, ptr=None, current=None, approval="synthetic-approval-not-real", out_name="proposal.json"):
        self.tc = tc
        self.tmp = tempfile.TemporaryDirectory(); tc.addCleanup(self.tmp.cleanup)
        d = Path(self.tmp.name)
        (d / "pointer.json").write_text(json.dumps(ptr or pointer()))
        (d / "fx.json").write_text(json.dumps(fx or fixture()))
        self.out = d / out_name
        self.args = ["--pointer", str(d / "pointer.json"), "--approval-record-id", approval, "--out", str(self.out), "--fixture", str(d / "fx.json"), "--now", NOW]
        if current is not None:
            (d / "current.json").write_text(json.dumps(current)); self.args += ["--current", str(d / "current.json")]

    def go(self):
        return b.main(self.args)


class BuildTests(unittest.TestCase):
    def test_golden(self):
        r = Run(self); self.assertEqual(r.go(), 0)
        self.assertEqual(r.out.read_text(encoding="utf-8"), GOLDEN.read_text(encoding="utf-8"))

    def test_two_runs_identical_and_stable_format(self):
        a, c = Run(self), Run(self); a.go(); c.go()
        self.assertEqual(a.out.read_bytes(), c.out.read_bytes())
        text = a.out.read_text(); self.assertTrue(text.endswith("}\n")); self.assertNotIn("\r", text)
        doc = json.loads(text)
        self.assertEqual(list(doc), ["schema", "channel", "candidate"])
        self.assertEqual(list(doc["candidate"]), ["version", "tag", "commit", "release_id", "asset_id", "asset", "size", "sha256", "layout", "approval_record_id"])

    def refused(self, r, why=None):
        self.assertEqual(r.go(), 1); self.assertFalse(r.out.exists()); self.assertEqual(os.listdir(r.out.parent).count(r.out.name), 0)
        self.assertFalse([n for n in os.listdir(r.out.parent) if n.startswith(".proposal-")])

    def test_each_failure_refuses_and_writes_nothing(self):
        def fx(f):
            x = fixture(); f(x); return x
        cases = {
            "bad approval": Run(self, approval="bad id!"),
            "empty approval": Run(self, approval=""),
            "wrong layout": Run(self, ptr=pointer(layout="portable-v1")),
            "wrong channel": Run(self, ptr=pointer(channel="prototype")),
            "wrong asset name": Run(self, ptr=pointer(asset="Setup.exe")),
            "proto version": Run(self, ptr=pointer(version="0.2.0-proto.2", tag="v0.2.0-proto.2")),
            "short commit": Run(self, ptr=pointer(commit="abc")),
            "short sha": Run(self, ptr=pointer(sha256="abc")),
            "bad url": Run(self, ptr=pointer(url="https://example.invalid/x.exe")),
            "draft": Run(self, fx=fx(lambda x: x["releases"]["11"].update(draft=True))),
            "not prerelease": Run(self, fx=fx(lambda x: x["releases"]["11"].update(prerelease=False))),
            "tag mismatch": Run(self, fx=fx(lambda x: x["releases"]["11"].update(tag_name="v0.2.0-beta.9"))),
            "future publication": Run(self, fx=fx(lambda x: x["releases"]["11"].update(published_at="2027-01-01T00:00:00Z"))),
            "asset not uploaded": Run(self, fx=fx(lambda x: (x["assets"]["22"].update(state="starter")))),
            "asset size": Run(self, fx=fx(lambda x: x["assets"]["22"].update(size=1))),
            "asset url": Run(self, fx=fx(lambda x: x["assets"]["22"].update(browser_download_url="https://example.invalid/x"))),
            "asset absent": Run(self, fx=fx(lambda x: x["asset_pages"].update({"11": [[]]}))),
            "tag moved": Run(self, fx=fx(lambda x: x["tag_refs"][TAG]["object"].update(sha="b" * 40))),
            "download tampered": Run(self, fx=fx(lambda x: x["downloads"].update({"22": base64.b64encode(b"MZ" + b"x" * (len(DATA) - 2)).decode()}))),
            "download wrong size": Run(self, fx=fx(lambda x: x["downloads"].update({"22": base64.b64encode(DATA + b"x").decode()}))),
            "not newer": Run(self, current={"schema": 1, "channel": "beta-notice", "candidate": {"version": VER}}),
            "older": Run(self, current={"schema": 1, "channel": "beta-notice", "candidate": {"version": "0.2.0-beta.3"}}),
            "refuses in-repo path": Run(self, out_name=os.path.join("x", ".github", "release", "approved-beta-notice.json")),
        }
        for name, r in cases.items():
            if "in-repo" in name: r.out.parent.mkdir(parents=True, exist_ok=True)
            with self.subTest(name):
                self.assertEqual(r.go(), 1, name); self.assertFalse(r.out.exists(), name)
                self.assertFalse([n for n in os.listdir(r.out.parent) if n.startswith(".proposal-")], name)

    def test_annotated_tag_resolves(self):
        x = fixture(); x["tag_refs"][TAG] = {"ref": "refs/tags/" + TAG, "object": {"type": "tag", "sha": "c" * 40}}
        x["tag_objs"]["c" * 40] = {"sha": "c" * 40, "object": {"type": "commit", "sha": COMMIT}}
        self.assertEqual(Run(self, fx=x).go(), 0)

    def test_newer_than_current_candidate_ok(self):
        cur = {"schema": 1, "channel": "beta-notice", "candidate": {"version": "0.2.0-beta.1"}}
        self.assertEqual(Run(self, current=cur).go(), 0)
        self.assertEqual(Run(self, current={"schema": 1, "channel": "beta-notice", "candidate": None}).go(), 0)

    def test_annotated_tag_loop_and_depth_refused(self):
        x = fixture(); x["tag_refs"][TAG] = {"ref": "refs/tags/" + TAG, "object": {"type": "tag", "sha": "c" * 40}}
        x["tag_objs"]["c" * 40] = {"sha": "c" * 40, "object": {"type": "tag", "sha": "c" * 40}}
        self.assertEqual(Run(self, fx=x).go(), 1)

    def test_other_site_files_untouched(self):
        r = Run(self); d = Path(r.tmp.name)
        files = {n: b"original-" + n.encode() for n in ("pointer-site.json", "downloads.json", "prototype-pointer.json")}
        for n, v in files.items(): (d / n).write_bytes(v)
        before = {n: hashlib.sha256((d / n).read_bytes()).hexdigest() for n in files}
        self.assertEqual(r.go(), 0)
        self.assertEqual(before, {n: hashlib.sha256((d / n).read_bytes()).hexdigest() for n in files})

    def test_old_prototype_catalog_still_validates(self):
        tag = "v0.1.0-proto.3"; asset = pick.ASSET
        rel = {"tag_name": tag, "draft": False, "prerelease": True, "assets": [
            {"name": asset, "browser_download_url": f"https://github.com/{b.REPO_FIXED}/releases/download/{tag}/{asset}"}, {"name": "manifest.json", "id": 1}]}
        man = {"schema": 1, "version": "0.1.0-proto.3", "channel": "prototype", "prerelease": True, "commit": COMMIT, "asset": asset,
               "size": 5, "sha256": "d" * 64, "unit_tests": "passed", "ui_gate": "passed", "layout": "portable-v1"}
        action, doc = up.classify([rel], {tag: man})
        self.assertEqual((action, doc["asset"]), ("candidate", asset))


if __name__ == "__main__":
    unittest.main()
