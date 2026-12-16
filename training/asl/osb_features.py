"""OSB ASL model input features: the single source of truth.

This file is pasted verbatim into the Kaggle notebook, and Sources/OSBCore/ASLFeatures.swift
is a line-for-line port. Change all three together, then regenerate the Swift fixture
(python3 training/asl/make_swift_fixture.py) and the test vectors (a new Kaggle run).

Coordinates are OSB's: x in 0...aspect (height-normalised), y in 0...1 from the BOTTOM.
Joint order (21 points): wrist, thumb CMC/MCP/IP/TIP, index MCP/PIP/DIP/TIP, middle ..., ring ...,
little ... (identical to MediaPipe's hand landmark order).

Face (optional, per frame): 3 points, [nose, eye, eye] (eye order doesn't matter). The nose is the
mean of the nose-tip/nostril points and each eye the mean of its outline, because those are the
points both MediaPipe (training) and Apple Vision (the app) can give. Hands are measured from the
nose in eye-widths, which is what tells a sign at the chin from one at the forehead.
"""
import numpy as np

T = 32                 # frames per sample after resampling
JOINTS = 21
PER_HAND = 1 + 2 + 2 * (JOINTS - 1)   # present, position (2), 20 joints relative to wrist (40)
HAND_FEATURES = 2 * PER_HAND          # 86
FACE_JOINTS = (0, 4, 8, 12)           # wrist, thumb tip, index tip, middle tip: placed against the face
FACE_FEATURES = 1 + 2 * len(FACE_JOINTS) * 2   # present + per hand slot 4 points x (x, y): 17
FEATURES = HAND_FEATURES + FACE_FEATURES       # 103
CLIP = 8.0
MIN_SCALE = 1e-4


def hand_present(h):
    """h: (21, 2) array, NaN where missing. A hand counts if wrist and middle MCP exist and are apart."""
    if h is None or np.isnan(h[0]).any() or np.isnan(h[9]).any():
        return False
    return float(np.hypot(*(h[9] - h[0]))) > MIN_SCALE


def face_present(f):
    """f: (3, 2) [nose, eye, eye], NaN where missing. Counts if all three exist and the eyes are apart."""
    if f is None or np.isnan(f).any():
        return False
    return float(np.hypot(*(f[1] - f[2]))) > MIN_SCALE

def frames_to_slots(frames, faces=None):
    """frames: list of lists of (21, 2) hands (any order, NaN for missing joints); faces: optional
    list of (3, 2) faces or None, one per frame. Keeps frames with at least one present hand; per
    frame sorts present hands by wrist x (OSB's handsByX) into 2 slots. Returns (slots (n, 2, 21, 2),
    faces (n, 3, 2)), NaN where missing."""
    out, out_faces = [], []
    for k, hands in enumerate(frames):
        present = sorted([h for h in hands if hand_present(h)], key=lambda h: h[0, 0])[:2]
        if not present:
            continue
        f = np.full((2, JOINTS, 2), np.nan, dtype=np.float64)
        for s, h in enumerate(present):
            f[s] = h
        out.append(f)
        face = None if faces is None else faces[k]
        out_faces.append(np.full((3, 2), np.nan) if face is None else np.asarray(face, dtype=np.float64))
    return np.array(out).reshape(-1, 2, JOINTS, 2), np.array(out_faces).reshape(-1, 3, 2)

def resample_indices(length, t=T, start=0.0, end=1.0):
    """Nearest-frame resampling: t indices spread evenly over [start, end] of the clip."""
    a, b = start * (length - 1), end * (length - 1)
    pos = a + (b - a) * np.arange(t) / (t - 1)
    return np.clip(np.floor(pos + 0.5).astype(np.int64), 0, length - 1)


def features(slots, faces=None):
    """slots: (T, 2, 21, 2) and faces: (T, 3, 2) or None, from frames_to_slots + resampling.
    Returns (T, 103) float32."""
    t_len = slots.shape[0]
    out = np.zeros((t_len, FEATURES), dtype=np.float64)
    present = np.zeros((t_len, 2), dtype=bool)
    scale = np.ones((t_len, 2))
    for t in range(t_len):
        for s in range(2):
            h = slots[t, s]
            if hand_present(h):
                present[t, s] = True
                scale[t, s] = np.hypot(*(h[9] - h[0]))
    if not present.any():
        return out.astype(np.float32)
    wrists = slots[:, :, 0, :][present]          # (n, 2)
    centre = wrists.mean(axis=0)
    mean_scale = scale[present].mean()
    for t in range(t_len):
        for s in range(2):
            if not present[t, s]:
                continue
            h = slots[t, s]
            base = s * PER_HAND
            out[t, base] = 1.0
            out[t, base + 1:base + 3] = np.clip((h[0] - centre) / mean_scale, -CLIP, CLIP)
            rel = (h[1:] - h[0]) / scale[t, s]
            rel = np.where(np.isnan(rel), 0.0, rel)   # a missing finger joint sits at the wrist
            out[t, base + 3:base + PER_HAND] = np.clip(rel, -CLIP, CLIP).reshape(-1)
    if faces is not None:
        for t in range(t_len):
            f = faces[t]
            if not face_present(f):
                continue
            nose, eye_width = f[0], np.hypot(*(f[1] - f[2]))
            out[t, HAND_FEATURES] = 1.0
            for s in range(2):
                if not present[t, s]:
                    continue
                for k, j in enumerate(FACE_JOINTS):
                    rel = (slots[t, s, j] - nose) / eye_width
                    rel = np.where(np.isnan(rel), 0.0, rel)
                    col = HAND_FEATURES + 1 + (s * len(FACE_JOINTS) + k) * 2
                    out[t, col:col + 2] = np.clip(rel, -CLIP, CLIP)
    return out.astype(np.float32)


def sample_features(frames, faces=None):
    """Full pipeline used at inference: raw frames (+ faces) -> (T, 103), or None if under 4 usable frames."""
    slots, face_slots = frames_to_slots(frames, faces)
    if len(slots) < 4:
        return None
    idx = resample_indices(len(slots))
    return features(slots[idx], face_slots[idx])
