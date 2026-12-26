"""Run only local diagnostic processes. The optional relief call is process-local."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
from run import ROOT, BASE, A, git, tree_id, compile_probe

parser = argparse.ArgumentParser()
parser.add_argument("fio", type=Path)
parser.add_argument("--cycles", type=int, default=500)
parser.add_argument("--exercise", type=int, default=120)
parser.add_argument("--contrast-only", action="store_true",
                    help="measure A alone with and without overlapping the old pack")
args = parser.parse_args()
if args.cycles < 2 or args.cycles % 2 or args.exercise < 0 or args.exercise % 2:
    parser.error("use even cycle counts")
if git('diff', '--name-only', BASE, '--', 'macos/pack', 'macos/Extras').strip():
    raise ValueError("requires baseline assets")
with tempfile.TemporaryDirectory(prefix='pack-memory-') as work:
    temp = Path(work)
    source = args.fio.resolve()
    if any(p.is_symlink() for p in source.rglob('*')):
        raise ValueError('Use a standalone FIO snapshot')
    fio = temp / "fio"
    shutil.copytree(source, fio)
    home = temp / 'home'
    home.mkdir()
    revisions = [A] if args.contrast_only else [BASE, A]
    cases = [('idle', args.cycles), ('exercise', args.exercise)]
    if args.contrast_only:
        cases = [('retain', args.cycles), ('drop-first', args.cycles)]
    for revision in revisions:
        compile_probe(temp, revision, 'memory.swift')
        for mode, n in cases:
            if not n:
                continue
            print(json.dumps(dict(revision=revision, sample=tree_id(fio), mode=mode)), flush=True)
            subprocess.run([temp/'test', ROOT/'macos', fio, str(n), mode], cwd=temp, check=True,
                           env=dict(os.environ, HOME=str(home), CFFIXED_USER_HOME=str(home)))
