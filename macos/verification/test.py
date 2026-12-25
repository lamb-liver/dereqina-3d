"""Build the actual Swift sources with an isolated AppKit test entry point."""
from pathlib import Path
import difflib, subprocess, sys, tempfile

v = Path(__file__).resolve().parent
root = v.parent
pack = Path(sys.argv[1]).expanduser().resolve()
real = '--real' in sys.argv
def read(name):
    return (v / (name + '.swift')).read_text() + '\n'

begin = read('begin')
sources = sorted(str(x) for x in (root / 'src').glob('*.swift') if x.name != 'main.swift')
head = 'import AppKit\nimport QuartzCore\n'
setup = """PetRuntime.defaults = prefs
CharacterPackCatalog.supportRootOverride = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("dereqina-support")
CharacterPackCatalog.packsRootOverride = CharacterPackCatalog.supportRoot.appendingPathComponent("packs")
PetRuntime.resources = URL(fileURLWithPath:CommandLine.arguments[2])
PetRuntime.cursor = { mockCursor }
PetRuntime.buttons = { 0 }
print("Host reduce motion:", PetRuntime.systemReduceMotion())
PetRuntime.systemReduceMotion = { false }
"""
if not real and '--recovery' not in sys.argv:
    setup += 'PetRuntime.windows = { _ in mockWindows }\n'
suite = read('helpers') + (read('real') if real else read('regression') + read('routing') + read('cases') + read('extra') + read('timing') + read('interaction') + read('character_pack'))
if '--recovery' in sys.argv:
    suite = read('helpers') + read('recovery')
elif '--startup' in sys.argv:
    suite = read('helpers') + read('startup')
elif '--desktop' in sys.argv:
    suite = read('helpers') + read('desktop')
elif '--replay' in sys.argv:
    suite = read('helpers') + read('replay')
elif '--dialog' in sys.argv:
    suite = read('helpers') + read('dialog')
main = head + '''
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
''' + begin + setup + 'let companion = Companion3D()\n' + read('panels') + suite
with tempfile.TemporaryDirectory() as d:
    f = Path(d)/'main.swift'
    f.write_text(main)
    exe = Path(d)/'runner'
    subprocess.run(['swiftc','-Onone','-target','arm64-apple-macos13.0',*sources,str(f),'-o',str(exe)],check=True)
    replay = '--replay' in sys.argv
    result = subprocess.run([str(exe),str(pack),str(root)], cwd=d, timeout=120,
                            stdout=subprocess.PIPE if replay else None, text=True)
    if result.returncode and result.stdout:
        print(result.stdout)
    result.check_returncode()
    if replay:
        expected = (v / 'replay.expected').read_text().splitlines(keepends=True)
        actual = [line for line in result.stdout.splitlines(keepends=True) if line.startswith('TRACE ')]
        if not actual or actual != expected:
            print(result.stdout)
            sys.exit("FAIL replay\n" + ''.join(difflib.unified_diff(expected, actual, 'Build 40', 'current')))
        print(f'PASS replay ({len(actual)} checkpoints)')
