#!/usr/bin/env python3
"""Generate data/network.json: routes, stops, interchanges, turntables.

Main circuit keeps the hand-placed stops from line.json (ids preserved so
campaigns/buildings keep referencing them) plus generated stops between.
The northern branch runs out to a minehead with a turntable.
"""
import json
import math
import random

rng = random.Random(20261225)

MAIN_PTS = [
    [-130.0, 0.0, -30.0], [-112.0, 0.0, -68.0], [-64.0, 0.0, -90.0],
    [-8.0, 0.0, -96.0], [52.0, 0.0, -88.0], [98.0, 0.0, -56.0],
    [122.0, 0.0, -8.0], [104.0, 0.0, 44.0], [68.0, 0.0, 78.0],
    [26.0, 0.0, 90.0], [-2.0, 0.0, 66.0], [-38.0, 0.0, 86.0],
    [-84.0, 0.0, 72.0], [-116.0, 0.0, 34.0],
]

# Northern branch: sweeps north-east out to a minehead, ten stops.
NORTH_PTS = [
    [40.0, 0.0, 86.0], [58.0, 0.0, 104.0], [74.0, 0.0, 122.0],
    [92.0, 0.0, 138.0], [112.0, 0.0, 150.0], [132.0, 0.0, 160.0],
    [150.0, 0.0, 172.0], [162.0, 0.0, 188.0],
]

NAME_POOL = [
    "Alder Cut", "Beacon Rise", "Clover Dub", "Dockside", "Ember Hall",
    "Fern Hollow", "Gale Post", "Hazel Row", "Ink Well", "Juniper Gate",
    "Kestrel End", "Lime Kiln", "Moss Bridge", "Nettle Fold", "Ockment",
    "Peat Stack", "Quill Bend", "Rookery", "Slate Row", "Thistle Hoe",
]

LEGACY = [
    ("central", "Puffington Central", 0.06, 1, "passenger"),
    ("granite", "Granite Head", 0.19, 1, "quarry"),
    ("bramley", "Bramley Woods", 0.33, -1, "passenger"),
    ("market", "Market Square", 0.47, 1, "market"),
    ("moor", "Moor View Point", 0.61, -1, "vista"),
    ("depot", "Willow Depot", 0.74, 1, "depot"),
    ("pit", "Stone Pit Sidings", 0.86, -1, "freight"),
]


def main_stops():
    stops = []
    used_t = sorted(t for (_, _, t, _, _) in LEGACY)
    for sid, name, t, side, kind in LEGACY:
        stops.append({"id": sid, "name": name, "t": t, "side": side, "kind": kind})
    # Generated fills between the legacy stops.
    gaps = []
    for i in range(len(used_t)):
        a = used_t[i]
        b = used_t[(i + 1) % len(used_t)]
        if b <= a:
            b += 1.0
        gaps.append((a, b))
    gi = 0
    for (a, b) in gaps:
        # One or two generated stops per gap, alternating kinds.
        n_fill = 2 if (b - a) > 0.16 else (1 if (b - a) >= 0.12 else 0)
        for k in range(n_fill):
            t = a + (b - a) * (k + 1) / (n_fill + 1)
            nm = NAME_POOL[gi % len(NAME_POOL)]
            gi += 1
            kind = "passenger" if rng.random() < 0.6 else ("market" if rng.random() < 0.5 else "vista")
            stops.append({"id": "gen_%d" % gi, "name": nm, "t": round(t, 4),
                          "side": rng.choice([1, -1]), "kind": kind})
    stops.sort(key=lambda s: s["t"])
    return stops


def north_stops():
    stops = []
    ts = [0.06, 0.15, 0.24, 0.33, 0.42, 0.51, 0.60, 0.69, 0.78, 0.90]
    names = NAME_POOL[8:] + ["Minehead Terminus"]
    for i, t in enumerate(ts):
        kind = "passenger" if i < 7 else ("vista" if i == 7 else "freight")
        stops.append({
            "id": "north_%d" % i,
            "name": names[i % len(names)],
            "t": t,
            "side": 1 if i % 2 == 0 else -1,
            "kind": kind,
        })
    return stops


network = {
    "routes": [
        {"id": "main", "closed": True, "points": MAIN_PTS, "stops": main_stops()},
        {"id": "north", "closed": False, "points": NORTH_PTS, "stops": north_stops(),
         "turntable_at_end": True},
    ],
    # Interchange: the branch joins the main circuit near [40, 86].
    "links": [
        {"from_route": "main", "near": [40.0, 0.0, 86.0],
         "to_route": "north", "to_start": True},
    ],
    "cargo_roles": {
        "sources": ["freight", "quarry"],
        "sinks": ["market", "central", "bramley", "moor"],
    },
}

with open("data/network.json", "w") as f:
    json.dump(network, f, indent=2)

print("routes:", [(r["id"], len(r["stops"])) for r in network["routes"]])