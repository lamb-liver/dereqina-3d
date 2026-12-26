"""macOS standalone catalog/loader microbenchmark. Never launch the desktop app."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
BASE = 'a2559ccd643c6e397a268a4e035837b3c568b9a0'
A = '000787128cc7e0de796b2383d0a8a8fcd03a9d08'


def git(*args):
    return subprocess.check_output(['git', '-C', ROOT, *args]).decode()


def compile_probe(temp, sha, harness='main.swift'):
    def src(name):
        return git('show', sha + ':macos/src/' + name + '.swift')

    # Only instrument scratch copies. Abort if a probe is missing or ambiguous.
    pack = src('PetPack')
    for key, line in [
        ('read', 'let bytes = try read(rel, as: .frame)'),
        ('decode', 'let start = i * s.maskWidth * s.maskHeight'),
        ('inflate', 'let count = s.frames * s.maskWidth * s.maskHeight'),
        ('wrap', 'guard let image = NSImage(data: data)'),
        ('evict', 'cache.removeValue(forKey: victim)'),
        ('hit', 'if lruOrder.last != id { touchLocked(id) }'),
        ('miss', 'loading.insert(id)'),
        ('prefetch', 'if enqueue { prefetchQueue.async'),
    ]:
        if pack.count(line) != 1:
            raise ValueError('Check probe location for ' + key)
        prefix = 'if enqueue { bump("prefetch") }\n' if key == 'prefetch' else f'bump("{key}")\n'
        pack = pack.replace(line, prefix + line)
    polish = src('Polish')
    start = polish.index('    static func packPathSafe')
    end = polish.index('\n    }', start) + 6
    (temp / 'PetPack.swift').write_text(pack + (HERE / 'probes.swift').read_text())
    (temp / 'CharacterPack.swift').write_text(src('CharacterPack'))
    (temp / 'Safe.swift').write_text('import Foundation\nenum Polish {\n' + polish[start:end] + '\n}')
    shutil.copyfile(HERE / harness, temp / 'main.swift')
    flags = ['-D', 'MEMORY'] if harness == 'memory.swift' else []
    subprocess.run(['swiftc', '-O', *flags, 'Safe.swift', 'PetPack.swift', 'CharacterPack.swift',
                    'main.swift', '-o', 'test'], cwd=temp, check=True)


def tree_id(path):
    digest = hashlib.sha256()
    for p in sorted(path.rglob('*')):
        if p.is_file() and not p.name.startswith('.'):
            digest.update(p.relative_to(path).as_posix().encode() + b'\0')
            digest.update(hashlib.sha256(p.read_bytes()).digest())
    return digest.hexdigest()


def run(temp, source, out, sha, count):
    fio = temp / 'fio'
    if any(p.is_symlink() for p in source.rglob('*')):
        raise ValueError('Use a standalone FIO snapshot')
    shutil.copytree(source, fio)
    manifest = json.loads((fio / 'manifest.json').read_text())
    missing = temp / 'missing'
    shutil.copytree(fio, missing, copy_function=os.link)
    (missing / manifest['clips'][0]['frameFiles'][0]).unlink()
    for n in [1, 3, 10, -1, -3, -10]:
        for i in range(abs(n)):
            item = temp / str(n) / f'pack{i}'
            # Positive counts use independent copies. Negative counts share asset inodes.
            if n < 0:
                shutil.copytree(fio, item, copy_function=os.link)
                (item / 'character.json').unlink()
            else:
                shutil.copytree(fio, item)
            meta = json.loads((fio / 'character.json').read_text())
            meta['id'] = f'pack{i}'
            (item / 'character.json').write_text(json.dumps(meta))
    home = temp / 'home'
    home.mkdir()
    for revision in [BASE, sha]:
        shutil.copytree(fio, temp / 'removing', copy_function=os.link)
        compile_probe(temp, revision)
        print(json.dumps(dict(revision=revision, sample=tree_id(fio),
                              baseClips=len(manifest['clips']))), file=out, flush=True)
        for case in ['1', '3', '10', '-1', '-3', '-10', 'load']:
            subprocess.run([temp / 'test', ROOT / 'macos', temp, case, str(count)],
                           env=dict(os.environ, HOME=str(home), CFFIXED_USER_HOME=str(home)),
                           cwd=temp, stdout=out, check=True)
        shutil.rmtree(temp / "gone")


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('fio', type=Path)
    parser.add_argument('--candidate', default=A)
    parser.add_argument('--switches', type=int, default=110)
    args = parser.parse_args()
    if git('diff', '--name-only', BASE, '--', 'macos/pack', 'macos/Extras').strip():
        raise ValueError('Benchmark requires unchanged base assets')
    with tempfile.TemporaryDirectory(prefix='pack-test-') as tmp:
        import sys
        run(Path(tmp), args.fio.resolve(), sys.stdout, git('rev-parse', args.candidate).strip(), args.switches)
