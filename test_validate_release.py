"""Offline regression tests; no network or REAPER installation required."""
import contextlib
import io
import json
import tempfile
import unittest
from pathlib import Path
import xml.etree.ElementTree as ET
import validate_release as v


class ValidatorTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.base = Path(self.tmp.name)
        self.commit = "a" * 40
        self.repo = "patch-34/test"
        self.mirror = self.base / "mirror"
        self.tree = self.mirror / self.repo / self.commit
        self.tree.mkdir(parents=True)
        self.files = {}
        self.root = ET.Element("index", name="Patch34 Scripts", version="1")
        cat = ET.SubElement(self.root, "category", name="Effects")
        pkg = ET.SubElement(cat, "reapack", name="Test.jsfx", type="effect")
        self.ver = ET.SubElement(pkg, "version", name="1.2.3")
        self.add_source("Test.jsfx", b"desc:Test\nversion:1.2.3\nfilename:0,asset.dat\n@init\nf=file_open(0);\n")
        self.add_source("asset.dat", b"test payload")
        self.add_file("Manual/demo.rpp", b'<REAPER_PROJECT 0.1\n <JS Test.jsfx ""\n >\n>\n')
        self.add_file("ReaPack/demo.rpp", b'<REAPER_PROJECT 0.1\n <JS "Patch34 Scripts/Effects/Test.jsfx" ""\n >\n>\n')
        self.config = {"schema": 1, "allowed_owners": ["patch-34"], "packages": {
            "Effects/Test.jsfx": {"single_commit": True, "required_files": ["Test.jsfx", "asset.dat"],
                "manual_effect_paths": {}, "demos": [{"manual": "Manual/demo.rpp", "reapack": "ReaPack/demo.rpp",
                   "expected_effects": ["Test.jsfx"]}]}}}

    def add_file(self, path, data):
        f = self.tree / path
        f.parent.mkdir(parents=True, exist_ok=True)
        f.write_bytes(data)
        url = v.raw_url(self.repo,self.commit,path)
        self.files[url] = {"sha256": v.sha256(data), "size": len(data), "git_blob_sha1": v.blob_sha(data)}
        return url

    def add_source(self, path, data):
        u = self.add_file(path,data)
        node = ET.SubElement(self.ver,"source",file=path,hash="1220"+v.sha256(data))
        node.text = u
        return node

    def run_audit(self, *extra):
        ET.ElementTree(self.root).write(self.base/"index.xml",encoding="utf-8")
        v.json_write(self.base/"config.json",self.config)
        v.json_write(self.base/"lock.json",{"schema":1,"files":self.files})
        with contextlib.redirect_stdout(io.StringIO()):
            rc = v.main(["--index",str(self.base/"index.xml"),"--config",str(self.base/"config.json"),
                         "--lock",str(self.base/"lock.json"),"--mirror",str(self.mirror),
                         "--require-lock","--report",str(self.base/"report.json"),*extra])
        return rc,json.loads((self.base/"report.json").read_text())

    def assert_fail(self, check):
        rc, report = self.run_audit()
        self.assertEqual(rc,1)
        self.assertTrue(any(x["status"]=="FAIL" and x["check"]==check for x in report["checks"]), report)

    def test_valid(self):
        rc,report=self.run_audit()
        self.assertEqual(rc,0)
        self.assertNotIn("FAIL",report["totals"])
        self.assertEqual(report["mode"],"offline-mirror")

    def test_tampered_hash(self):
        (self.tree/"asset.dat").write_bytes(b"tampered")
        self.assert_fail("LOCK")

    def test_wrong_native_hash(self):
        self.ver.findall("source")[1].set("hash","1220"+"0"*64)
        self.assert_fail("XML_HASH")

    def test_missing_payload(self):
        (self.tree/"asset.dat").unlink()
        self.assert_fail("FETCH")

    def test_unpinned_url(self):
        self.ver.findall("source")[0].text = v.raw_url(self.repo,"main","Test.jsfx")
        self.assert_fail("SOURCE")

    def test_dependency_missing_from_index(self):
        self.ver.remove(self.ver.findall("source")[1])
        self.assert_fail("DEP")

    def test_case_sensitive_dependency(self):
        node=self.ver.findall("source")[1]
        node.set("file","Asset.dat")
        self.assert_fail("DEP")

    def test_wrong_version(self):
        self.ver.set("name","1.2.4")
        self.assert_fail("VERSION")

    def test_reapack_wrong_path(self):
        self.add_file("ReaPack/demo.rpp",b'<REAPER_PROJECT 0.1\n <JS Test.jsfx ""\n >\n>\n')
        self.assert_fail("RPP_PATH")

    def test_missing_lock(self):
        self.files.pop(self.ver.findall("source")[1].text)
        self.assert_fail("LOCK")

    def test_duplicate_target(self):
        self.add_source("asset.dat",b"test payload")
        self.assert_fail("DESTINATION")

    def test_missing_action(self):
        self.config["packages"]["Effects/Test.jsfx"]["required_actions"]=["Setup.lua"]
        self.assert_fail("ACTION")

    def test_unknown_package(self):
        rc,r=self.run_audit("--package","not-here")
        self.assertEqual(rc,1)
        self.assertTrue(any(x["check"]=="SELECTION" and x["status"]=="FAIL" for x in r["checks"]))

    def test_candidate_is_not_written_on_failure(self):
        p=self.base/"candidate.json"
        (self.tree/"asset.dat").write_bytes(b"tampered")
        self.run_audit("--write-lock",str(p))
        self.assertFalse(p.exists())

    def test_import_and_comment_ignored(self):
        d=v.dependencies('import lib.jsfx-inc\n// filename:9,ghost.wav\nfilename:0,x.wav\nfile_open("preset.ini");')
        self.assertIn(("import","lib.jsfx-inc",None),d)
        self.assertIn(("filename","x.wav",0),d)
        self.assertIn(("file_open","preset.ini",None),d)
        self.assertNotIn(("filename","ghost.wav",9),d)

    def test_url_and_path_traversal(self):
        for value in ("../x","/abs","D:/x","a/../b"):
            with self.assertRaises(ValueError):
                v.safe_path(value)
        with self.assertRaises(ValueError):
            v.parse_url("https://evil.example/patch-34/test/"+self.commit+"/x",{"patch-34"})


if __name__=="__main__":
    unittest.main(verbosity=2)
