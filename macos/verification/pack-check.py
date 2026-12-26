"""Exercise the release binary on copied packs only."""
from pathlib import Path
import json, os, subprocess, tempfile, shutil, zlib
root = Path(__file__).resolve().parents[1]
app = root.parent / '德蕾琪娜3D.app/Contents'
exe = app/'MacOS/Dereqina3D'
def run(folder, valid=True, specs=29, reason=None):
    r = subprocess.run([str(exe),'--self-test','--pack',str(folder)],text=True,capture_output=True,timeout=30)
    if valid:
        assert r.returncode == 0 and f'specs={specs},' in r.stdout and '完整播放' in r.stdout, r.returncode
    else:
        assert r.returncode == 1 and 'ERROR:' in r.stderr, r.returncode
        assert str(folder) not in r.stderr + r.stdout, 'private pack path in diagnostics'
        if reason:
            assert reason in r.stderr, reason
run(app/'Resources/pack')
print('PASS standalone bundled resources and full stretch')
import hashlib
pack_manifest = (root/'pack'/'manifest.json').read_bytes()
assert hashlib.sha256(pack_manifest).hexdigest() == '1a90fe627dd028e0fa062be83a3400f8ae04bcd5c8799b110595fa13c58dd16b'
extras_meta = json.loads((root/'Extras'/'manifest.json').read_text())
extras_ids = {clip['id']: clip for clip in extras_meta['clips']}
for cid, frames, seated, angle in [('tilt', 36, False, 0), ('seattilt', 36, True, 35), ('twirl', 48, False, 0),
                                  ('stretch', 69, False, 0), ('greeting', 60, False, 0),
                                  ('flight', 18, True, 35), ('wriggle', 24, False, 0),
                                  ('wind', 240, False, 0), ('boot', 30, False, 0), ('leftboot', 30, False, 0)]:
    clip = extras_ids[cid]
    assert clip['frames'] == frames and clip['fps'] == 15
    assert clip['seated'] is seated and clip['angle'] == angle
    assert (root/'Extras'/clip['maskFile']).is_file()
    for rel in clip['frameFiles']:
        assert (root/'Extras'/rel).is_file(), rel
print('PASS pack manifest hash unchanged and Extras lists overridden clips')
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
    # Whitespace changes the manifest digest, so only the base animations apply.
    manifest.write_bytes(saved.ljust(2_000_000))
    run(f,specs=12)
    manifest.write_bytes(saved.ljust(2_000_001))
    run(f,False,reason='manifest.json 超過')
    meta = json.loads(saved)
    meta['clips'] *= 6
    manifest.write_text(json.dumps(meta))
    run(f,False,reason='64 段')
    manifest.write_bytes(saved)
    for name, limit, category in [('frames/idle/003.png', 8_000_000, 'PNG 影格'),
                                  ('masks/idle.deflate', 20_000_000, '壓縮遮罩')]:
        path = f/name
        before = path.read_bytes()
        with path.open('wb') as stream:
            stream.truncate(limit + 1)
        run(f,False,reason=category+' 超過')
        path.write_bytes(before)
    frame = f/'frames/idle/003.png'
    before = frame.read_bytes()
    frame.write_bytes(before[:16] + (144).to_bytes(4,'big') + before[20:])
    run(f,False,reason='PNG 損壞或尺寸不符')
    frame.write_bytes(before)
    if os.geteuid() != 0:
        mode = frame.stat().st_mode
        try:
            frame.chmod(0)
            run(f,False,reason='PNG 影格 缺少或無法讀取')
        finally:
            frame.chmod(mode)
        print('PASS unreadable frame')
    print('PASS exact manifest limit, clip count, file limits, PNG dimensions and private diagnostics')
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
