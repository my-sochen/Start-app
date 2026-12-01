"""Offline tests for the additive installer-v1 layout (beta channel, installer-only release).
Synthetic fixtures only. Old prototype (portable-v1, zip) behaviour must be unchanged."""
import hashlib, sys, unittest
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import pick_release_pointer as p
import verify_served as vs
import catalog_projection as c
import update_pointer as up

SHA = "a" * 40
ZIP = "StartApp-win-x64.zip"
DATA = b"MZ" + b"x" * 50
DIGEST = hashlib.sha256(DATA).hexdigest()
BETA = "0.2.0-beta.1"
PROTO = "0.1.0-proto.3"


def iname(ver):
    return "CTW-Launcher-Setup-" + ver + ".exe"


def release(ver, assets):
    tag = "v" + ver
    return {"tag_name": tag, "draft": False, "prerelease": True,
            "assets": [{"name": n, "id": 1, "browser_download_url": f"https://github.com/{vs.REPO}/releases/download/{tag}/{n}"} for n in assets]}


def beta_release(assets=None, ver=BETA):
    return release(ver, assets if assets is not None else ("manifest.json", iname(ver), iname(ver) + ".sha256"))


def manifest(ver=BETA, name=None, installer=True, **kw):
    m = {"schema": 1, "version": ver, "channel": "beta" if "beta" in ver else "prototype", "prerelease": True,
         "commit": SHA, "asset": ZIP, "size": 123, "sha256": "b" * 64, "layout": "portable-v1",
         "unit_tests": "passed", "ui_gate": "passed"}
    if installer:
        m["installer"] = {"name": name or iname(ver), "size": len(DATA), "sha256": DIGEST}
    m.update(kw)
    return m


def tag(ver):
    return "v" + ver


class BetaInstallerTests(unittest.TestCase):
    def sel(self, r, m):
        return p.select_installer_pointer([r], {r["tag_name"]: m})

    def test_installer_only_beta_selected(self):
        i = self.sel(beta_release(), manifest())
        doc = p.installer_pointer_document(i)
        self.assertEqual((doc["layout"], doc["channel"], doc["asset"]), ("installer-v1", "beta", iname(BETA)))
        self.assertIsNone(vs.installer_pointer_error(doc))

    def test_beta_release_makes_no_portable_record(self):
        r, m = beta_release(), manifest()
        self.assertIsNone(p.select_pointer([r], {r["tag_name"]: m})[0])
        pointer, catalog = c.project([r], {r["tag_name"]: m})
        self.assertIsNone(pointer["candidate"])
        self.assertEqual(catalog["entries"], [])

    def test_beta_with_zip_attached_still_no_portable_record(self):
        r = beta_release(("manifest.json", ZIP, iname(BETA), iname(BETA) + ".sha256"))
        self.assertIsNone(p.select_pointer([r], {r["tag_name"]: manifest()})[0])

    def test_installer_or_checksum_or_manifest_missing(self):
        n = iname(BETA)
        for assets in (("manifest.json", n + ".sha256"), ("manifest.json", n), (n, n + ".sha256")):
            self.assertIsNone(self.sel(beta_release(assets), manifest()), assets)
        self.assertIsNone(self.sel(beta_release(), manifest(installer=False)))

    def test_wrong_installer_names_rejected(self):
        for bad in ("Setup.exe", "CTW-Launcher-Setup-x.exe", iname("0.1.0-beta.9"), iname(BETA) + ".zip", ZIP):
            r = beta_release(("manifest.json", bad, bad + ".sha256"))
            self.assertIsNone(self.sel(r, manifest(name=bad)), bad)

    def test_gates_still_apply(self):
        r = beta_release()
        self.assertIsNone(self.sel(r, manifest(ui_gate="failed")))
        self.assertIsNone(self.sel(r, manifest(unit_tests="failed")))
        self.assertIsNone(self.sel(r, manifest(channel="prototype")))

    def test_proto_tag_never_gets_installer_pointer(self):
        r = release(PROTO, ("manifest.json", iname(PROTO), iname(PROTO) + ".sha256"))
        self.assertIsNone(self.sel(r, manifest(PROTO)))


class OldPrototypeUnchanged(unittest.TestCase):
    def test_old_prototype_still_selected_and_projected(self):
        r = release(PROTO, (ZIP, "manifest.json"))
        m = manifest(PROTO, installer=False)
        z = p.select_pointer([r], {r["tag_name"]: m})[0]
        self.assertEqual(z["url"].rsplit("/", 1)[1], ZIP)
        self.assertNotIn("layout", p.pointer_document(z))
        pointer, catalog = c.project([r], {r["tag_name"]: m})
        self.assertEqual((pointer["layout"], pointer["asset"]), ("portable-v1", ZIP))
        action, doc = up.classify([r], {r["tag_name"]: m})
        self.assertEqual((action, doc["asset"]), ("candidate", ZIP))

    def test_old_prototype_wins_when_beta_also_exists(self):
        old = release(PROTO, (ZIP, "manifest.json")); b = beta_release()
        rels = [b, old]; ms = {old["tag_name"]: manifest(PROTO, installer=False), b["tag_name"]: manifest()}
        pointer, catalog = c.project(rels, ms)
        self.assertEqual(pointer["tag"], tag(PROTO))
        self.assertEqual([e["tag"] for e in catalog["entries"]], [tag(PROTO)])

    def test_proto_with_zip_and_installer_keeps_zip_pointer(self):
        r = release(PROTO, (ZIP, "manifest.json", iname(PROTO), iname(PROTO) + ".sha256"))
        self.assertEqual(c.project([r], {r["tag_name"]: manifest(PROTO)})[0]["asset"], ZIP)

    def test_layout_asset_cross_rejected(self):
        self.assertIsNotNone(p.layout_asset_error("portable-v1", iname(BETA)))
        self.assertIsNotNone(p.layout_asset_error("installer-v1", ZIP))
        self.assertIsNone(p.layout_asset_error("portable-v1", ZIP))
        self.assertIsNone(p.layout_asset_error("installer-v1", iname(BETA)))


class ServedTests(unittest.TestCase):
    def doc(self):
        r = beta_release()
        return p.installer_pointer_document(p.select_installer_pointer([r], {r["tag_name"]: manifest()}))

    def test_match(self):
        self.assertIsNone(vs.installer_matches_served(self.doc(), DATA))

    def test_sha_mismatch(self):
        self.assertIn("sha256", vs.installer_matches_served(self.doc(), b"MZ" + b"y" * 50))

    def test_size_mismatch(self):
        self.assertIn("size", vs.installer_matches_served(self.doc(), DATA + b"z"))

    def test_bad_name_url_channel(self):
        d = self.doc(); d["asset"] = ZIP
        self.assertIsNotNone(vs.installer_pointer_error(d))
        d = self.doc(); d["url"] = d["url"].replace(iname(BETA), "other.exe")
        self.assertIsNotNone(vs.installer_pointer_error(d))
        d = self.doc(); d["channel"] = "prototype"
        self.assertIsNotNone(vs.installer_pointer_error(d))

    def test_portable_pointer_not_accepted_as_installer(self):
        r = release(PROTO, (ZIP, "manifest.json"))
        z = p.pointer_document(p.select_pointer([r], {r["tag_name"]: manifest(PROTO, installer=False)})[0])
        self.assertIsNotNone(vs.installer_pointer_error(z))


if __name__ == "__main__":
    unittest.main()
