"""Writes Tests/OSBCoreTests/Fixtures/asl-features.synthetic.json: random clips run through
osb_features.py, so the Swift port (Sources/OSBCore/ASLFeatures.swift) can be checked against the
reference in CI. Synthetic data only: no competition data goes in the repo.

    python3 training/asl/make_swift_fixture.py
"""
import json, pathlib
import numpy as np
import osb_features as F

here = pathlib.Path(__file__).resolve().parent
out = here.parent.parent / "Tests/OSBCoreTests/Fixtures/asl-features.synthetic.json"
rng = np.random.default_rng(7)


def r6(v):
    return round(float(v), 6)


def make_hand(cx, cy, size):
    h = np.stack([cx + rng.normal(0, size, 21), cy + rng.normal(0, size, 21)], -1)
    return h


def clip(n, faces=True, edge=False):
    frames = []
    for f in range(n):
        hands = []
        for cx in (0.6, 1.2):
            if rng.random() < 0.2:
                continue                                   # hand not seen this frame
            h = make_hand(cx + rng.normal(0, .05), .5 + rng.normal(0, .05), .06)
            if rng.random() < 0.15:
                h[rng.integers(1, 21)] = np.nan            # a joint Vision wasn't sure of
            if rng.random() < 0.05:
                h[0] = np.nan                              # no wrist: hand doesn't count
            if edge and f % 7 == 3:
                h[8] = h[0] + 5.0                          # far-off fingertip: clipped to ±8
            hands.append(h)
        face = None
        if faces and rng.random() < 0.85:
            nose = np.array([0.9 + rng.normal(0, .02), .75 + rng.normal(0, .02)])
            eyes = [nose + [-.05, .06], nose + [.05, .06]]
            if edge and f % 11 == 5:
                eyes[1] = eyes[0].copy()                   # eyes coincide: face not usable
            face = np.stack([nose, *eyes])
        frames.append((hands, face))
    return frames


def to_json(frames):
    js = lambda h: [None if np.isnan(p).any() else [r6(p[0]), r6(p[1])] for p in h]
    return [{"hands": [js(h) for h in hands], "face": None if face is None else js(face)} for hands, face in frames]


def from_json(frames):
    # Features are computed from the rounded numbers the Swift test will read.
    arr = lambda h: np.array([[np.nan, np.nan] if p is None else p for p in h], dtype=np.float64)
    return [[arr(h) for h in f["hands"]] for f in frames], [None if f["face"] is None else arr(f["face"]) for f in frames]


cases = []
for name, n, faces, edge in [("short", 3, True, False), ("typical", 24, True, False), ("long", 150, True, True),
                             ("no face", 40, False, False), ("exactly four frames", 4, True, True), ("edges", 60, True, True)]:
    frames = to_json(clip(n, faces, edge))
    hands, face = from_json(frames)
    feats = F.sample_features(hands, face)
    cases.append({"name": name, "frames": frames,
                  "features": None if feats is None else [r6(v) for v in feats.reshape(-1)]})

out.write_text(json.dumps({"T": F.T, "features": F.FEATURES, "cases": cases}, separators=(",", ":")))
print("wrote", out.relative_to(here.parent.parent), [(c["name"], c["features"] is not None) for c in cases])
