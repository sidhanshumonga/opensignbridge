"""OSB ASL model input features: the single source of truth.

This file is pasted verbatim into the Kaggle notebook, and Sources/OSBCore/ASLFeatures.swift
is a line-for-line port. Change all three together, and regenerate the test vectors.

Coordinates are OSB's: x in 0...aspect (height-normalised), y in 0...1 from the BOTTOM.
Joint order (21 points): wrist, thumb CMC/MCP/IP/TIP, index MCP/PIP/DIP/TIP, middle ..., ring ...,
little ... (identical to MediaPipe's hand landmark order).
"""
import numpy as np

T = 32                 # frames per sample after resampling
JOINTS = 21
PER_HAND = 1 + 2 + 2 * (JOINTS - 1)   # present, position (2), 20 joints relative to wrist (40)
FEATURES = 2 * PER_HAND               # 86
CLIP = 8.0
MIN_SCALE = 1e-4


def hand_present(h):
    """h: (21, 2) array, NaN where missing. A hand counts if wrist and middle MCP exist and are apart."""
    if h is None or np.isnan(h[0]).any() or np.isnan(h[9]).any():
        return False
    return float(np.hypot(*(h[9] - h[0]))) > MIN_SCALE


def frames_to_slots(frames):
    """frames: list of lists of (21, 2) hands (any order, NaN for missing joints).
    Keeps frames with at least one present hand; per frame sorts present hands by wrist x (OSB's
    handsByX): slot 0 = leftmost. Returns (L, 2, 21, 2) with NaN for an empty slot."""
    out = []
    for hands in frames:
        present = sorted([h for h in hands if hand_present(h)], key=lambda h: h[0, 0])[:2]
        if not present:
            continue
        f = np.full((2, JOINTS, 2), np.nan, dtype=np.float64)
        for s, h in enumerate(present):
            f[s] = h
        out.append(f)
    return np.array(out).reshape(-1, 2, JOINTS, 2)


def resample_indices(length, t=T, start=0.0, end=1.0):
    """Nearest-frame resampling: t indices spread evenly over [start, end] of the clip."""
    a, b = start * (length - 1), end * (length - 1)
    pos = a + (b - a) * np.arange(t) / (t - 1)
    return np.clip(np.floor(pos + 0.5).astype(np.int64), 0, length - 1)


def features(slots):
    """slots: (T, 2, 21, 2) from frames_to_slots + resampling. Returns (T, 86) float32."""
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
    return out.astype(np.float32)


def sample_features(frames):
    """Full pipeline used at inference: raw frames -> (T, 86), or None if under 4 usable frames."""
    slots = frames_to_slots(frames)
    if len(slots) < 4:
        return None
    return features(slots[resample_indices(len(slots))])
