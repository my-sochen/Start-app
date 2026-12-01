"""Synthetic ZIP structure tests only. No executable code or release produced."""
import hashlib,json,subprocess,sys,tempfile,unittest,zipfile
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
SHA='a'*40
VERSION='0.1.0-proto.2'
class CandidateTests(unittest.TestCase):
 def check(self,layout,entries,expected,manifest_layout=True,reason=None):
  with tempfile.TemporaryDirectory() as tmp:
   d=Path(tmp);z=d/'StartApp-win-x64.zip'
   with zipfile.ZipFile(z,'w') as out:
    for name in entries:
     out.writestr(name, f'{SHA} {VERSION}' if name.endswith('PROTOTYPE-NOTICE.txt') else 'synthetic')
   digest=hashlib.sha256(z.read_bytes()).hexdigest()
   (d/(z.name+'.sha256')).write_text(f'{digest} {z.name}')
   (d/'BUILDINFO.txt').write_text(f'commit: {SHA}\nversion: {VERSION}\nsha256: {digest}\n')
   command=[sys.executable,str(ROOT/'.github/release/make_manifest.py'),'--dir',tmp,'--sha',SHA,'--version',VERSION,'--ui-gate','passed','--layout',layout]
   subprocess.run(command,check=True,stdout=subprocess.PIPE)
   if not manifest_layout:
    p=d/'manifest.json';m=json.loads(p.read_text());m.pop('layout',None);p.write_text(json.dumps(m))
   result=subprocess.run([sys.executable,str(ROOT/'.github/release/verify_candidate.py'),'--dir',tmp,'--sha',SHA,'--version',VERSION,'--layout',layout],capture_output=True,text=True)
   self.assertEqual(result.returncode,expected,result.stdout+result.stderr)
   if reason:self.assertIn(reason,result.stdout)
 def test_portable_pass(self):self.check('portable',self.portable(),0)
 def test_portable_optional_shortcut_helper_pass(self):self.check('portable',self.portable()+['Create-DesktopShortcut.ps1'],0)
 def test_other_root_script_rejected(self):self.check('portable',self.portable()+['Other.ps1'],1,reason='unexpected portable ZIP entry')
 def test_near_named_helper_rejected(self):self.check('portable',self.portable()+['Create-DesktopShortcut.ps1.bak'],1,reason='unexpected portable ZIP entry')
 def test_case_changed_helper_rejected(self):self.check('portable',self.portable()+['create-desktopshortcut.ps1'],1,reason='unexpected portable ZIP entry')
 def test_helper_without_launcher_rejected(self):self.check('portable',self.portable()[1:]+['Create-DesktopShortcut.ps1'],1,reason='portable root must contain')
 def test_helper_without_instructions_rejected(self):self.check('portable',[n for n in self.portable() if n!='START-HERE.txt']+['Create-DesktopShortcut.ps1'],1,reason='portable root must contain')
 def test_root_helper_directory_rejected(self):self.check('portable',self.portable()+['Create-DesktopShortcut.ps1/x'],1,reason='unexpected portable ZIP entry')
 def test_duplicate_helper_rejected(self):self.check('portable',self.portable()+['Create-DesktopShortcut.ps1','Create-DesktopShortcut.ps1'],1,reason='ZIP has duplicate entries')
 def test_helper_traversal_rejected(self):self.check('portable',self.portable()+['Create-DesktopShortcut.ps1/../escape'],1,reason='ZIP contains unsafe path')
 def test_legacy_still_passes(self):self.check('legacy',['StartApp.App.exe','PROTOTYPE-NOTICE.txt','KNOWN-LIMITS.txt'],0)
 def test_no_launcher(self):self.check('portable',self.portable()[1:],1)
 def test_no_actual_app(self):self.check('portable',[n for n in self.portable() if n!='App/StartApp.App.exe'],1)
 def test_no_payload_notice(self):self.check('portable',[n for n in self.portable() if 'NOTICE'not in n],1)
 def test_no_layout_manifest(self):self.check('portable',self.portable(),1,False)
 def test_root_payload_rejected(self):self.check('portable',self.portable()+['StartApp.App.exe'],1)
 def test_traversal_rejected(self):self.check('portable',self.portable()+['App/../../escape'],1,reason='ZIP contains unsafe path')
 def test_nested_drive_rejected(self):self.check('portable',self.portable()+['App/C:/x'],1,reason='ZIP contains unsafe path')
 def test_ads_rejected(self):self.check('portable',self.portable()+['App/file:stream'],1,reason='ZIP contains unsafe path')
 def test_backslash_rejected(self):self.check('portable',self.portable()+['App/..\\escape'],1,reason='ZIP contains unsafe path')
 def installer_case(self,mutate=None,expected=0,reason=None,name=None):
  with tempfile.TemporaryDirectory() as tmp:
   d=Path(tmp);z=d/'StartApp-win-x64.zip'
   with zipfile.ZipFile(z,'w') as out:
    for n in self.portable():
     out.writestr(n, f'{SHA} {VERSION}' if n.endswith('PROTOTYPE-NOTICE.txt') else 'synthetic')
   digest=hashlib.sha256(z.read_bytes()).hexdigest()
   (d/(z.name+'.sha256')).write_text(f'{digest} {z.name}')
   (d/'BUILDINFO.txt').write_text(f'commit: {SHA}\nversion: {VERSION}\nsha256: {digest}\n')
   inst=name or f'CTW-Launcher-Setup-{VERSION}.exe'
   (d/inst).write_bytes(b'MZ'+b'x'*40)
   h=hashlib.sha256((d/inst).read_bytes()).hexdigest()
   (d/(inst+'.sha256')).write_text(f'{h}  {inst}\n')
   (d/'CTW-Launcher-win-x64.zip').write_bytes(z.read_bytes())
   (d/'CTW-Launcher-win-x64.zip.sha256').write_text(f'{digest}  CTW-Launcher-win-x64.zip\n')
   r=subprocess.run([sys.executable,str(ROOT/'.github/release/make_manifest.py'),'--dir',tmp,'--sha',SHA,'--version',VERSION,'--ui-gate','passed','--layout','portable'],capture_output=True,text=True)
   if r.returncode!=0:
    self.assertNotEqual(expected,0,r.stderr);return
   if mutate:mutate(d,inst)
   res=subprocess.run([sys.executable,str(ROOT/'.github/release/verify_candidate.py'),'--dir',tmp,'--sha',SHA,'--version',VERSION,'--layout','portable'],capture_output=True,text=True)
   self.assertEqual(res.returncode,expected,res.stdout+res.stderr)
   if reason:self.assertIn(reason,res.stdout)
 def test_installer_pass(self):self.installer_case()
 def test_installer_manifest_entry(self):
  def m(d,i):
   mf=json.loads((d/'manifest.json').read_text());self.assertEqual(mf['installer']['name'],i);self.assertEqual(mf['installer']['size'],42)
  self.installer_case(m)
 def test_installer_wrong_version_rejected(self):self.installer_case(expected=1,reason='installer version',name='CTW-Launcher-Setup-0.9.9.exe')
 def test_installer_bad_name_rejected(self):self.installer_case(expected=1,name='CTW-Launcher-Setup-bad.exe')
 def test_installer_not_mz_rejected(self):self.installer_case(lambda d,i:(d/i).write_bytes(b'PK'+b'x'*40),1,'not a Windows executable')
 def test_installer_changed_after_manifest_rejected(self):self.installer_case(lambda d,i:(d/i).write_bytes(b'MZ'+b'y'*40),1,'sha256')
 def test_installer_checksum_file_wrong_rejected(self):self.installer_case(lambda d,i:(d/(i+'.sha256')).write_text('0'*64+'  '+i),1,'sha256 file')
 def test_installer_missing_checksum_rejected(self):self.installer_case(lambda d,i:(d/(i+'.sha256')).unlink(),1,'.sha256')
 def test_ctw_zip_copy_must_match_zip(self):self.installer_case(lambda d,i:(d/'CTW-Launcher-win-x64.zip').write_bytes(b'other'),1,'differs')
 @staticmethod
 def portable():return ['CTW-Launcher.exe','START-HERE.txt','App/StartApp.App.exe','App/PROTOTYPE-NOTICE.txt','App/KNOWN-LIMITS.txt']
if __name__=='__main__':unittest.main()
