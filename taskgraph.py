#!/usr/bin/env python3
"""Prints roots of an exported Nx task graph and the tasks that every jar module's
`package` task transitively depends on. Usage: python3 -I taskgraph.py logs/taskgraph-layoutA.json"""
import json, sys
d = json.load(open(sys.argv[1]))["tasks"]
deps = d["dependencies"]
short = lambda t: t.replace("com.example.repro:", "")
def closure(t, seen=None):
    seen = set() if seen is None else seen
    for x in (e["id"] if isinstance(e, dict) else e for e in deps.get(t, [])):
        if x not in seen:
            seen.add(x); closure(x, seen)
    return seen
print("tasks:", len(d["tasks"]))
print("roots:", ", ".join(sorted(short(r) for r in d["roots"])))
mods = sorted({t.split(":")[1] for t in d["tasks"] if t.endswith(":package")} - {"root", "parent"})
common = set.intersection(*(closure(f"com.example.repro:{m}:package") for m in mods))
other = {t for t in common if t.split(":")[1] in ("root", "parent")}
print("modules:", ", ".join(mods))
print(f"common dependencies of all {len(mods)} module package tasks that belong to root/parent ({len(other)}):")
order = ["validate","initialize","generate-sources","process-sources","generate-resources","process-resources","compile","process-classes","generate-test-sources","process-test-sources","generate-test-resources","process-test-resources","test-compile","process-test-classes","test","prepare-package","package","pre-integration-test","integration-test","post-integration-test","verify","install"]
for p in sorted({t.split(":")[1] for t in other}):
    ts = sorted((t.split(":",2)[2] for t in other if t.split(":")[1]==p), key=lambda x: order.index(x) if x in order else 99)
    print(f"  {p}: {', '.join(ts)}")
