#!/usr/bin/env python3
"""Join several SignalTap .csv exports of the classifier input into one file for train_templates.py.

    python3 scripts/merge_captures.py OUT.csv IN1.csv IN2.csv ...
    python3 scripts/merge_captures.py data/recordings/ee.csv data/recordings/voice*/ee*.csv

Why: the gate's noise floor tracks up while someone sings, so one steady note keeps the gate open for only
~1-2 s (about 12-35 stored frames). Several short takes per vowel, joined, give the 100+ frames training needs.

Keeps the header of the first file, then the data rows of every file in which no field is X (positions the
acquisition never filled). Every file must have the same columns (the same .stp). Prints the frames per take
so a short or failed take is easy to spot.
"""
import re, sys

def read(path):
    lines = open(path, errors="replace").read().splitlines()
    starts = [k for k, l in enumerate(lines) if l.startswith("Data:")]
    if not starts:
        sys.exit(f"{path}: no 'Data:' line - is this a SignalTap CSV export?")
    i = starts[0]
    rows = [l for l in lines[i + 2:]
            if l.strip() and not re.search(r"[xXzZ]", ",".join(l.split(",")[1:]))]
    return lines[:i + 2], lines[i + 1], rows

def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    out, ins = sys.argv[1], [p for p in sys.argv[2:] if p != sys.argv[1]]
    head = columns = None
    total, merged = 0, []
    for p in ins:
        h, cols, rows = read(p)
        if columns is None:
            head, columns = h, cols
        elif cols != columns:
            sys.exit(f"{p}: different columns from {ins[0]} (recorded with a different .stp?)")
        flag = "   <-- short take, consider re-recording" if len(rows) < 8 else ""
        print(f"  {p}: {len(rows)} frames{flag}")
        merged += rows
        total += len(rows)
    open(out, "w").write("\n".join(head + merged) + "\n")
    print(f"wrote {out}: {total} frames from {len(ins)} takes")

if __name__ == "__main__":
    main()
