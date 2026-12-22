"""Exercise the release binary on copied packs only."""
from pathlib import Path
import subprocess, tempfile, shutil, zlib
root = Path(__file__).resolve().parents[1]
app = root.parent / '德蕾琪娜3D.app/Contents'
exe = app/'MacOS/Dereqina3D'
def run(folder, valid=True):
    r = subprocess.run([str(exe),'--self-test','--pack',str(folder)],text=True,capture_output=True,timeout=30)
    if valid:
        assert r.returncode == 0 and 'specs=26' in r.stdout and '完整播放' in r.stdout, r
    else:
        assert r.returncode == 1 and 'ERROR:' in r.stderr, r.returncode
        assert str(folder) not in r.stderr + r.stdout, 'private pack path in diagnostics'
run(app/'Resources/pack')
print('PASS standalone bundled resources and full stretch')
with tempfile.TemporaryDirectory() as d:
    f = Path(d)/'copy'
    shutil.copytree(root/'pack', f)
    for name in ['frames/idle/003.png', 'masks/stretch.deflate','manifest.json']:
        path = f/name
        before = path.read_bytes()
        path.write_bytes(before[:31])
        run(f,False)
        path.write_bytes(before)
    manifest = f/'manifest.json'
    saved = manifest.read_bytes()
    manifest.write_bytes(b' ' * 2_000_001)
    run(f,False)
    manifest.write_bytes(saved)
    mask = f/'masks/idle.deflate'
    outside = f.parent/'outside.deflate'
    mask.rename(outside)
    mask.symlink_to(outside)
    run(f,False)
    mask.unlink()
    outside.rename(mask)
    moved = f.rename(f.parent/'moved')
    run(f,False)
    run(moved)
    print('PASS oversized manifest, external symlink and relocated pack')
    print('PASS rejected truncated PNG, mask and manifest, restored pack valid')
m = zlib.decompress((app/'Resources/pack/masks/stretch.deflate').read_bytes(),-15)
assert len(m)==69*156*144
for i in range(69):
    frame=m[i*156*144:(i+1)*156*144]
    assert max(frame[:144]+frame[-144:]+frame[::144]+frame[143::144])<=24
    assert max(frame[150*144:151*144])>24 and max(frame[151*144:])<=24
print('PASS 69 masks, four clear edges and stable foot row 150')
