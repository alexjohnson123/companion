"""Exports every dog's frames, and the manifest the app reads them by.

    python3 export.py              every dog
    python3 export.py bean yeti    just those
    python3 export.py sheets DIR   a contact sheet of each dog, for eyeballing

Adding a dog: write `<name>.py` with NAME, RGB and FRAMES (copy bean.py for a
drawn dog; ANCHORS is optional), add it to DOGS below, run this, then add the
case to the `Companion` enum in the app. `kit.py` has the contract the art
must meet.
"""
import importlib, sys
import kit

DOGS = ['rogue', 'zara', 'bean', 'yeti']

if __name__ == '__main__':
    args = sys.argv[1:]
    if args[:1] == ['sheets']:
        for name in DOGS:
            dog = importlib.import_module(name)
            kit.check(dog.NAME, dog.FRAMES, dog.RGB)
            kit.sheet(f"{args[1]}/{name}-sheet.png", dog.FRAMES, dog.RGB)
    else:
        for name in args or DOGS:
            dog = importlib.import_module(name)
            kit.export(dog.NAME, dog.FRAMES, dog.RGB, fixed=getattr(dog, 'ANCHORS', None))
