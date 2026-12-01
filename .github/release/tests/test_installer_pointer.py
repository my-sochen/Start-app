"""Offline tests for the additive installer-v1 layout. Synthetic fixtures only.
The portable-v1 zip pointer must be unaffected by an installer being present."""
import copy, hashlib, sys, unittest
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import pick_release_pointer as p
import verify_served as vs
import catalog_projection as c
import update_pointer as up

SHA = "a" * 40
VER = "0.2.0-proto.1"
TAG = "v" + VER
NAME = "CTW-Launcher-Setup-" + VER + ".exe"
DATA = b"MZ" + b"x" * 50
DIGEST = hashlib.sha256(DATA).hexdigest()


def release(assets=("StartApp-win-x64.zip", "manifest.json", NAME, NAME + ".sha256")):
    return {"tag_name": TAG, "draft": False, "prerelease": True,
            "assets": [{"name": n, "id": 1, "browser_download_url": f"https://github.com/{vs.REPO}/releases/download/{TAG}/{n}"} for n in assets]}


def manifest(installer=True, name=NAME):
    m = {"schema": 1, "version": VER, "channel": "prototype", "prerelease": True, "commit": SHA,
         "asset": "StartApp-win-x64.zip", "size": 123, "sha256": "b" * 64, "layout": "portable-v1",
         "unit_tests": "passed", "ui_gate": "passed"}
    if installer:
        m["installer"] = {"name": name, "size": len(DATA), "sha256": DIGEST}
    return m


class PickerTests(unittest.TestCase):
    def test_zip_and_installer_both_pointers(self):
        r, m = release(), manifest()
        z = p.select_pointer([r], {TAG: m})[0]
        i = p.select_installer_pointer([r], {TAG: m})
        self.assertEqual(z["url"].rsplit("/", 1)[1], "StartApp-win-x64.zip")
        self.assertEqual(i["asset"], NAME)
        doc = p.installer_pointer_document(i)
        self.assertEqual(doc["layout"], "installer-v1")
        self.assertIsNone(vs.installer_pointer_error(doc))
        self.assertNotIn("layout", p.pointer_document(z))   # portable-v1 pointer shape unchanged
        self.assertEqual(p.pointer_document(z)["asset"], "StartApp-win-x64.zip")

    def test_installer_missing_keeps_zip_pointer(self):
        r, m = release(("StartApp-win-x64.zip", "manifest.json")), manifest(installer=False)
        self.assertIsNotNone(p.select_pointer([r], {TAG: m})[0])
        self.assertIsNone(p.select_installer_pointer([r], {TAG: m}))

    def test_installer_asset_missing_from_release(self):
        r = release(("StartApp-win-x64.zip", "manifest.json"))
        self.assertIsNone(p.select_installer_pointer([r], {TAG: manifest()}))

    def test_installer_only_release(self):
        r = release(("manifest.json", NAME, NAME + ".sha256"))
        self.assertIsNone(p.select_pointer([r], {TAG: manifest()})[0])      # portable-v1 needs the zip
        self.assertEqual(p.select_installer_pointer([r], {TAG: manifest()})["asset"], NAME)

    def test_installer_without_checksum_asset_rejected(self):
        r = release(("manifest.json", NAME))
        self.assertIsNone(p.select_installer_pointer([r], {TAG: manifest()}))

    def test_installer_only_still_needs_passed_gates(self):
        r = release(("manifest.json", NAME, NAME + ".sha256"))
        m = manifest(); m["ui_gate"] = "failed"
        self.assertIsNone(p.select_installer_pointer([r], {TAG: m}))

    def test_wrong_installer_names_rejected(self):
        for bad in ("Setup.exe", "CTW-Launcher-Setup-x.exe", "CTW-Launcher-Setup-0.1.0-proto.9.exe", NAME + ".zip", "StartApp-win-x64.zip"):
            r = release(("StartApp-win-x64.zip", "manifest.json", bad, bad + ".sha256"))
            self.assertIsNone(p.select_installer_pointer([r], {TAG: manifest(name=bad)}), bad)

    def test_layout_asset_cross_rejected(self):
        self.assertIsNotNone(p.layout_asset_error("portable-v1", NAME))
        self.assertIsNotNone(p.layout_asset_error("installer-v1", "StartApp-win-x64.zip"))
        self.assertIsNone(p.layout_asset_error("portable-v1", "StartApp-win-x64.zip"))
        self.assertIsNone(p.layout_asset_error("installer-v1", NAME))

    def test_update_pointer_classify_still_selects_zip(self):
        action, doc = up.classify([release()], {TAG: manifest()})
        self.assertEqual((action, doc["asset"]), ("candidate", "StartApp-win-x64.zip"))


class CatalogTests(unittest.TestCase):
    def test_projection_selects_zip_with_exe_attached(self):
        pointer, catalog = c.project([release()], {TAG: manifest()})
        self.assertEqual(pointer["asset"], "StartApp-win-x64.zip")
        self.assertEqual(pointer["layout"], "portable-v1")
        self.assertEqual(catalog["entries"][0]["asset"], "StartApp-win-x64.zip")
        self.assertNotIn(".exe", pointer["url"])

    def test_old_app_catalog_view_unchanged(self):
        old = release(("StartApp-win-x64.zip", "manifest.json"))
        pointer, catalog = c.project([old], {TAG: manifest(installer=False)})
        self.assertEqual((pointer["layout"], pointer["asset"]), ("portable-v1", "StartApp-win-x64.zip"))
        self.assertEqual(len(catalog["entries"]), 1)


class ServedTests(unittest.TestCase):
    def doc(self):
        return p.installer_pointer_document(p.select_installer_pointer([release()], {TAG: manifest()}))

    def test_match(self):
        self.assertIsNone(vs.installer_matches_served(self.doc(), DATA))

    def test_sha_mismatch(self):
        self.assertIn("sha256", vs.installer_matches_served(self.doc(), b"MZ" + b"y" * 50))

    def test_size_mismatch(self):
        self.assertIn("size", vs.installer_matches_served(self.doc(), DATA + b"z"))

    def test_bad_name_and_url(self):
        d = self.doc(); d["asset"] = "StartApp-win-x64.zip"
        self.assertIsNotNone(vs.installer_pointer_error(d))
        d = self.doc(); d["url"] = d["url"].replace(NAME, "other.exe")
        self.assertIsNotNone(vs.installer_pointer_error(d))

    def test_portable_pointer_not_accepted_as_installer(self):
        z = p.pointer_document(p.select_pointer([release()], {TAG: manifest()})[0])
        self.assertIsNotNone(vs.installer_pointer_error(z))


if __name__ == "__main__":
    unittest.main()
