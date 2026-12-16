"""Builds osb_asl_train.ipynb from the cells below (keeps the notebook diffable and reviewable).
Run: python3 build_notebook.py"""
import json, pathlib

here = pathlib.Path(__file__).parent
FEATURES_SRC = (here / "osb_features.py").read_text()

cells = []
def md(s): cells.append(("markdown", s.strip("\n")))
def code(s): cells.append(("code", s.strip("\n")))

md(r"""
# OpenSignBridge: ASL sign recogniser

Trains OSB's on-device American Sign Language recogniser on the
**Google – Isolated Sign Language Recognition** data (250 signs, MediaPipe hand landmarks), and exports
it as a Core ML model for the Mac app. The data never leaves Kaggle; the outputs are a few megabytes.

**Before running**
1. Accept the competition rules: https://www.kaggle.com/competitions/asl-signs/rules
2. This notebook must have the `asl-signs` competition data attached (*Add Input → Competitions → asl-signs*).
3. *Settings*: **Accelerator → GPU** (T4 ×2 or P100) and **Internet → On** (to install `coremltools`).
   Both need a phone-verified Kaggle account.
4. Click **Save Version → Save & Run All (Commit)**. It runs in the background (about 30–60 min); you can
   close the tab.

**Outputs** (Output tab of the saved version) — download `osb_asl_model.zip`:
- `OSB-ASL.mlpackage` — the Core ML model (input `features` 1×32×103 → probabilities over 250 signs)
- `labels.json` — class index → sign
- `testvectors.json` — inputs, features and expected predictions, so OSB's Swift port can be checked
- `metrics.json` — held-out accuracy (signers the model never saw)
- `model_state.pt`, `model_traced.pt` — PyTorch weights, for re-export without retraining

Feature definition: `training/asl/osb_features.py` in the OSB repo (pasted below). Hands only for now;
face and body landmarks are a later step.
""")

code(r"""
# ---- Settings ----
SMOKE = False          # True: tiny run (2k samples, 2 epochs) to check the pipeline end to end
EPOCHS = 2 if SMOKE else 80
BATCH = 256
LR = 1e-3
WEIGHT_DECAY = 0.05
SEED = 42
MAX_RAW_FRAMES = 128   # long clips are thinned to this before caching
VAL_PARTICIPANTS = 2   # whole signers held out, so the score reflects new signers

import os, sys, json, math, time, random, subprocess, zipfile, shutil
import numpy as np, pandas as pd
OUT = '/kaggle/working'

def find_data(root='/kaggle/input'):
    # Kaggle mounts competition data at different depths depending on the
    # notebook version, e.g. /kaggle/input/asl-signs or
    # /kaggle/input/competitions/asl-signs. Look for the folder holding both files.
    for here, dirs, files in os.walk(root):
        if 'train.csv' in files and 'sign_to_prediction_index_map.json' in files:
            return here
        if here.count(os.sep) - root.count(os.sep) >= 3:
            dirs[:] = []   # the data never sits deeper; don't walk 94k parquet files
    return None

DATA = find_data()
if DATA is None:
    attached = sorted(os.listdir('/kaggle/input')) if os.path.isdir('/kaggle/input') else []
    raise SystemExit(
        'The asl-signs competition data is not attached to this notebook.\n'
        'In the right-hand panel: Input → Add Input → Competitions → search "asl-signs" → Add.\n'
        f'Currently attached under /kaggle/input: {attached or "nothing"}')
print('Data found at', DATA)
random.seed(SEED); np.random.seed(SEED)
""")

code(r"""
# coremltools converts the trained model to Apple's format. Needs Internet → On.
# It is only imported inside a separate process (see "Model"), so a native crash there can't kill training.
from importlib import metadata
try:
    CT_VERSION = metadata.version('coremltools')
except metadata.PackageNotFoundError:
    r = subprocess.run([sys.executable, '-m', 'pip', 'install', '-q', 'coremltools'], capture_output=True, text=True)
    print(r.stdout[-2000:], r.stderr[-2000:])
    CT_VERSION = metadata.version('coremltools')
import torch, torch.nn as nn, torch.nn.functional as F_
print('torch', torch.__version__, '| coremltools', CT_VERSION, '| GPU:', torch.cuda.is_available() and torch.cuda.get_device_name(0))
assert torch.cuda.is_available(), 'Turn on a GPU accelerator in Settings.'
DEV = 'cuda'
torch.manual_seed(SEED)
""")

md("## Feature definition (shared with the Swift app)")
code("# === osb_features.py (verbatim) ===\n" + FEATURES_SRC.replace('"""', "'''"))

md("## Load hand landmarks")
code(r"""
import pyarrow.parquet as pq
from multiprocessing import Pool

train = pd.read_csv(f'{DATA}/train.csv')
label_map = json.load(open(f'{DATA}/sign_to_prediction_index_map.json'))
labels = [None] * len(label_map)
for sign, i in label_map.items(): labels[i] = sign
train['y'] = train['sign'].map(label_map)
if SMOKE: train = train.sample(2000, random_state=SEED).reset_index(drop=True)
print(len(train), 'clips,', train.participant_id.nunique(), 'signers,', len(labels), 'signs')

HAND_TYPES = {'left_hand': 0, 'right_hand': 1}
# MediaPipe face mesh points averaged into OSB's 3 face points (Apple Vision gives the same regions):
# nose = tip + nostril wings, then each eye's outline (outer/inner corner, top, bottom).
FACE_GROUPS = [[1, 2, 98, 327], [33, 133, 159, 145], [362, 263, 386, 374]]
FACE_IDX = sorted({i for g in FACE_GROUPS for i in g})

def load_clip(path):
    # MediaPipe (x right, y DOWN, 0..1) -> OSB (x right, y UP). Aspect is unknown here; training
    # stretches x randomly so the model copes with any camera shape.
    t = pq.read_table(f'{DATA}/{path}', columns=['frame', 'type', 'landmark_index', 'x', 'y'],
                      filters=[[('type', 'in', list(HAND_TYPES))],
                               [('type', '=', 'face'), ('landmark_index', 'in', FACE_IDX)]]).to_pandas()
    face_rows = t[t.type == 'face']
    t = t[t.type != 'face']
    if t.empty: return None
    frames = np.sort(t.frame.unique())
    fi = np.searchsorted(frames, t.frame.values)
    hi = t.type.map(HAND_TYPES).values
    arr = np.full((len(frames), 2, JOINTS, 2), np.nan, dtype=np.float32)
    arr[fi, hi, t.landmark_index.values, 0] = t.x.values
    arr[fi, hi, t.landmark_index.values, 1] = 1.0 - t.y.values
    face = np.full((len(frames), 3, 2), np.nan, dtype=np.float32)
    if not face_rows.empty:
        on = np.isin(face_rows.frame.values, frames)
        fr = face_rows[on]
        pts = np.full((len(frames), 478, 2), np.nan, dtype=np.float32)
        ffi = np.searchsorted(frames, fr.frame.values)
        pts[ffi, fr.landmark_index.values, 0] = fr.x.values
        pts[ffi, fr.landmark_index.values, 1] = 1.0 - fr.y.values
        for g, idx in enumerate(FACE_GROUPS):
            face[:, g] = pts[:, idx].mean(axis=1)      # NaN unless every point of the group exists
    keep = [f for f in range(len(arr)) if hand_present(arr[f, 0]) or hand_present(arr[f, 1])]
    if len(keep) < 4: return None
    arr, face = arr[keep], face[keep]
    if len(arr) > MAX_RAW_FRAMES:
        r = resample_indices(len(arr), MAX_RAW_FRAMES); arr, face = arr[r], face[r]
    return arr, face

t0 = time.time()
with Pool(os.cpu_count()) as pool:
    clips = list(pool.imap(load_clip, train.path.tolist(), chunksize=64))
print(f'loaded in {time.time() - t0:.0f}s')
ok = np.array([c is not None for c in clips])
print(f'usable clips: {ok.sum()} / {len(clips)} (the rest have under 4 frames with a hand)')
train = train[ok].reset_index(drop=True)
clips = [c for c in clips if c is not None]

N = len(clips)
RAW = np.full((N, MAX_RAW_FRAMES, 2, JOINTS, 2), np.nan, dtype=np.float32)
FACE = np.full((N, MAX_RAW_FRAMES, 3, 2), np.nan, dtype=np.float32)
LENS = np.zeros(N, dtype=np.int64)
for i, (c, f) in enumerate(clips):
    RAW[i, :len(c)] = c; FACE[i, :len(f)] = f; LENS[i] = len(c)
face_ok = ~np.isnan(FACE).any(-1).any(-1)
print(f'face found in {face_ok.sum() / max(1, LENS.sum()):.1%} of frames with hands')
Y = train.y.values.astype(np.int64)
del clips; import gc; gc.collect()
print('frames per clip: median', int(np.median(LENS)), 'max', LENS.max(), f'| cache {RAW.nbytes / 1e9:.1f} GB')
""")

md("## GPU feature pipeline (must equal the reference above)")
code(r"""
def torch_features(raw, lens, face, train=False):
    # raw: (B, MAX_RAW_FRAMES, 2, 21, 2), face: (B, MAX_RAW_FRAMES, 3, 2) float32 with NaN;
    # lens: (B,). Returns (B, T, 103) float32.
    B = raw.shape[0]; dev = raw.device
    L = lens.double()
    if train:
        crop = torch.rand(B, device=dev) < 0.8
        a = torch.where(crop, torch.rand(B, device=dev, dtype=torch.float64) * 0.1, torch.zeros(B, device=dev, dtype=torch.float64))
        b = torch.where(crop, 1 - torch.rand(B, device=dev, dtype=torch.float64) * 0.1, torch.ones(B, device=dev, dtype=torch.float64))
    else:
        a = torch.zeros(B, device=dev, dtype=torch.float64); b = torch.ones(B, device=dev, dtype=torch.float64)
    s0, s1 = a * (L - 1), b * (L - 1)
    pos = s0[:, None] + (s1 - s0)[:, None] * torch.arange(T, device=dev, dtype=torch.float64) / (T - 1)
    idx = torch.minimum(torch.floor(pos + 0.5).long().clamp(min=0), (lens - 1)[:, None])
    x = raw[torch.arange(B, device=dev)[:, None], idx].float()          # (B, T, 2, 21, 2)
    fc = face[torch.arange(B, device=dev)[:, None], idx].float()        # (B, T, 3, 2)

    if train:
        # Apple Vision and MediaPipe don't place the nose and eyes identically: shift the nose and
        # scale the eye width a little per sample, so the model doesn't depend on the exact spot.
        eye_w = torch.linalg.norm(fc[:, :, 1] - fc[:, :, 2], dim=-1)  # (B, T)
        shift = (torch.rand(B, 1, 2, device=dev) * 2 - 1) * 0.12 * eye_w[..., None]
        mid = (fc[:, :, 1] + fc[:, :, 2]) / 2
        k = torch.exp(torch.empty(B, 1, 1, device=dev).uniform_(math.log(0.88), math.log(1.12)))
        fc = torch.stack([fc[:, :, 0] + shift, mid + (fc[:, :, 1] - mid) * k, mid + (fc[:, :, 2] - mid) * k], 2)
        n_pts = x.shape[2] * x.shape[3]
        both = torch.cat([x.reshape(B, T, n_pts, 2), fc], 2)              # transform hands and face together
        flip = (torch.rand(B, device=dev) < 0.5).float() * -2 + 1     # mirror: left-handed signing
        stretch = torch.exp(torch.empty(B, device=dev).uniform_(math.log(0.6), math.log(1.7)))
        theta = torch.empty(B, device=dev).uniform_(-0.26, 0.26)       # about ±15°
        cx = both[..., 0] * (flip * stretch)[:, None, None]
        cy = both[..., 1]
        c, s = torch.cos(theta)[:, None, None], torch.sin(theta)[:, None, None]
        both = torch.stack([c * cx - s * cy, s * cx + c * cy], -1)
        both = both + torch.randn_like(both) * 0.003
        x, fc = both[:, :, :n_pts].reshape(B, T, 2, JOINTS, 2), both[:, :, n_pts:]

    wrist, mcp = x[..., 0, :], x[..., 9, :]
    d = torch.linalg.norm(mcp - wrist, dim=-1)
    present = ~torch.isnan(wrist).any(-1) & ~torch.isnan(mcp).any(-1) & (torch.nan_to_num(d, nan=0.0) > MIN_SCALE)
    key = torch.where(present, wrist[..., 0], torch.full_like(d, float('inf')))
    order = torch.argsort(key, dim=2, stable=True)                     # OSB handsByX: leftmost first
    x = torch.take_along_dim(x, order[..., None, None], dim=2)
    present = torch.take_along_dim(present, order, dim=2)
    d = torch.take_along_dim(d, order, dim=2)
    wrist = x[..., 0, :]

    scale = torch.where(present, d, torch.ones_like(d))
    pm = present.float()
    rel = (x[..., 1:, :] - x[..., :1, :]) / scale[..., None, None]
    rel = torch.nan_to_num(rel, nan=0.0).clamp(-CLIP, CLIP) * pm[..., None, None]
    cnt = pm.sum((1, 2)).clamp(min=1)
    centre = torch.nan_to_num(wrist * pm[..., None]).sum((1, 2)) / cnt[:, None]
    mean_scale = (scale * pm).sum((1, 2)) / cnt
    p = (wrist - centre[:, None, None, :]) / mean_scale[:, None, None, None]
    p = torch.nan_to_num(p, nan=0.0).clamp(-CLIP, CLIP) * pm[..., None]
    feat = torch.cat([pm[..., None], p, rel.flatten(-2)], -1)          # (B, T, 2, 43)

    nose = fc[:, :, 0]
    eye_w = torch.linalg.norm(fc[:, :, 1] - fc[:, :, 2], dim=-1)
    fp = (~torch.isnan(fc).any(-1).any(-1) & (torch.nan_to_num(eye_w, nan=0.0) > MIN_SCALE)).float()   # (B, T)
    pts = x[:, :, :, list(FACE_JOINTS), :]                              # (B, T, 2, 4, 2), sorted slots
    on_face = (pts - nose[:, :, None, None, :]) / torch.where(fp > 0, eye_w, torch.ones_like(eye_w))[:, :, None, None, None]
    on_face = torch.nan_to_num(on_face, nan=0.0).clamp(-CLIP, CLIP) * pm[..., None, None] * fp[:, :, None, None, None]
    return torch.cat([feat.reshape(B, T, HAND_FEATURES), fp[..., None], on_face.reshape(B, T, -1)], -1)

RAW_T = torch.from_numpy(RAW).to(DEV)
FACE_T = torch.from_numpy(FACE).to(DEV)
LENS_T = torch.from_numpy(LENS).to(DEV)
Y_T = torch.from_numpy(Y).to(DEV)

# Parity check against the numpy reference (what the Swift app implements).
check = np.random.default_rng(0).choice(N, size=min(200, N), replace=False)
gpu = torch_features(RAW_T[check], LENS_T[check], FACE_T[check]).cpu().numpy()
worst = 0.0
for k, i in enumerate(check):
    frames = [[h for h in RAW[i, f].astype(np.float64)] for f in range(LENS[i])]
    faces = [FACE[i, f].astype(np.float64) for f in range(LENS[i])]
    ref = sample_features(frames, faces)
    worst = max(worst, float(np.abs(ref - gpu[k]).max()))
print('max |numpy - torch| =', worst)
assert worst < 1e-3, 'GPU features differ from the reference; fix before training.'
""")

md("## Model")
code(r"""
MODEL_SRC = '''
import math, torch, torch.nn as nn, torch.nn.functional as F_

class ConvBlock(nn.Module):
    def __init__(self, d, k=5, drop=0.2):
        super().__init__()
        self.dw = nn.Conv1d(d, d, k, padding=k // 2, groups=d)
        self.pw = nn.Conv1d(d, d, 1)
        self.norm = nn.LayerNorm(d)
        self.drop = nn.Dropout(drop)
    def forward(self, x):                      # (B, T, D)
        y = self.pw(F_.gelu(self.dw(x.transpose(1, 2)))).transpose(1, 2)
        return x + self.drop(self.norm(y))

class Attention(nn.Module):
    def __init__(self, d, heads=4, drop=0.2):
        super().__init__()
        self.h, self.dk = heads, d // heads
        self.qkv = nn.Linear(d, 3 * d); self.out = nn.Linear(d, d)
        self.norm1, self.norm2 = nn.LayerNorm(d), nn.LayerNorm(d)
        self.mlp = nn.Sequential(nn.Linear(d, 2 * d), nn.GELU(), nn.Dropout(drop), nn.Linear(2 * d, d))
        self.drop = nn.Dropout(drop)
    def forward(self, x):
        B, T_, D = x.shape
        q, k, v = self.qkv(self.norm1(x)).reshape(B, T_, 3, self.h, self.dk).permute(2, 0, 3, 1, 4)
        a = torch.softmax(q @ k.transpose(-1, -2) / math.sqrt(self.dk), dim=-1)
        y = (a @ v).transpose(1, 2).reshape(B, T_, D)
        x = x + self.drop(self.out(y))
        return x + self.drop(self.mlp(self.norm2(x)))

class SignNet(nn.Module):
    def __init__(self, n_classes, t, features, d=192):
        super().__init__()
        self.inp = nn.Linear(features, d)
        self.pos = nn.Parameter(torch.zeros(1, t, d))
        self.blocks = nn.Sequential(ConvBlock(d), ConvBlock(d), ConvBlock(d), Attention(d), ConvBlock(d), Attention(d))
        self.norm = nn.LayerNorm(d)
        self.head = nn.Sequential(nn.Dropout(0.3), nn.Linear(d, n_classes))
    def forward(self, x):                      # (B, T, features) -> logits (B, C)
        x = self.blocks(self.inp(x) + self.pos)
        return self.head(self.norm(x).mean(1))

class WithSoftmax(nn.Module):                  # what ships: probabilities, for a Core ML classifier
    def __init__(self, m): super().__init__(); self.m = m
    def forward(self, x): return torch.softmax(self.m(x), dim=-1)
'''

EXPORT_SRC = '''
import json, sys, torch
sys.path.insert(0, '/tmp/osb')
from osb_model import SignNet, WithSoftmax
import coremltools as ct
state, labels_path, out, t, features = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4]), int(sys.argv[5])
labels = json.load(open(labels_path))
model = SignNet(len(labels), t, features)
model.load_state_dict(torch.load(state, map_location='cpu'))
traced = torch.jit.trace(WithSoftmax(model.eval()).eval(), torch.zeros(1, t, features))
ml = ct.convert(traced, inputs=[ct.TensorType(name='features', shape=(1, t, features))],
                classifier_config=ct.ClassifierConfig(labels), convert_to='mlprogram',
                compute_precision=ct.precision.FLOAT32,   # half precision flips close calls vs PyTorch
                minimum_deployment_target=ct.target.macOS14)
ml.short_description = 'OpenSignBridge ASL isolated-sign recogniser (250 signs, hand and face landmarks).'
ml.input_description['features'] = f'osb_features: {t} frames x {features} hand and face features'
ml.save(out)
print('saved', out)
'''

os.makedirs('/tmp/osb', exist_ok=True)
open('/tmp/osb/osb_model.py', 'w').write(MODEL_SRC)
open('/tmp/osb/export_coreml.py', 'w').write(EXPORT_SRC)
sys.path.insert(0, '/tmp/osb')
from osb_model import SignNet, WithSoftmax
json.dump(labels, open(f'{OUT}/labels.json', 'w'), indent=1)

def export_coreml(model, path):
    # Runs in its own process: coremltools' native code can crash, and that must not take
    # the notebook (and hours of training) down with it. Returns True if the .mlpackage exists.
    state = '/tmp/osb/export_state.pt'
    torch.save({k: v.detach().cpu() for k, v in model.state_dict().items()}, state)
    r = subprocess.run([sys.executable, '/tmp/osb/export_coreml.py', state, f'{OUT}/labels.json', path, str(T), str(FEATURES)],
                       capture_output=True, text=True)
    ok = r.returncode == 0 and os.path.exists(path)
    if not ok:
        print(f'Core ML export failed (exit {r.returncode}). Training is unaffected; the weights can be converted on a Mac.')
        print(r.stderr[-3000:])
    return ok

# Check the export early, but don't stop if it fails: training still produces usable weights.
SMOKE_OK = export_coreml(SignNet(len(labels), T, FEATURES), '/tmp/smoke.mlpackage')
shutil.rmtree('/tmp/smoke.mlpackage', ignore_errors=True)
print('Core ML export works.' if SMOKE_OK else 'Continuing without the early export check.',
      'Parameters:', sum(p.numel() for p in SignNet(len(labels), T, FEATURES).parameters()))
""")

md("## Train (held-out signers for validation)")
code(r"""
parts = np.array(sorted(train.participant_id.unique()))
val_parts = np.random.default_rng(SEED).choice(parts, size=VAL_PARTICIPANTS, replace=False)
val_mask = train.participant_id.isin(val_parts).values
tr_idx = torch.from_numpy(np.where(~val_mask)[0]).to(DEV)
va_idx = torch.from_numpy(np.where(val_mask)[0]).to(DEV)
print(f'train {len(tr_idx)} clips | val {len(va_idx)} clips from signers {list(val_parts)}')

print('starting training', flush=True)
model = SignNet(len(labels), T, FEATURES).to(DEV)
opt = torch.optim.AdamW(model.parameters(), lr=LR, weight_decay=WEIGHT_DECAY)
steps = EPOCHS * math.ceil(len(tr_idx) / BATCH)
sched = torch.optim.lr_scheduler.OneCycleLR(opt, max_lr=LR, total_steps=steps, pct_start=0.1)
scaler = torch.amp.GradScaler('cuda')
loss_fn = nn.CrossEntropyLoss(label_smoothing=0.1)

@torch.no_grad()
def evaluate(idx):
    model.eval(); correct = top5 = 0; probs = []
    for s in range(0, len(idx), 1024):
        b = idx[s:s + 1024]
        with torch.autocast('cuda', dtype=torch.float16):
            out = model(torch_features(RAW_T[b], LENS_T[b], FACE_T[b])).float()
        p = out.softmax(-1); probs.append(p.cpu())
        correct += (p.argmax(-1) == Y_T[b]).sum().item()
        top5 += (p.topk(5, -1).indices == Y_T[b][:, None]).any(-1).sum().item()
    return correct / len(idx), top5 / len(idx), torch.cat(probs)

best, best_state, history = 0.0, None, []
for epoch in range(EPOCHS):
    model.train(); t0 = time.time(); total = 0.0
    perm = tr_idx[torch.randperm(len(tr_idx), device=DEV)]
    for s in range(0, len(perm), BATCH):
        b = perm[s:s + BATCH]
        with torch.autocast('cuda', dtype=torch.float16):
            loss = loss_fn(model(torch_features(RAW_T[b], LENS_T[b], FACE_T[b], train=True)), Y_T[b])
        opt.zero_grad(set_to_none=True)
        scaler.scale(loss).backward(); scaler.unscale_(opt)
        nn.utils.clip_grad_norm_(model.parameters(), 1.0)
        scaler.step(opt); scaler.update(); sched.step()
        total += loss.item() * len(b)
    acc, acc5, _ = evaluate(va_idx)
    history.append({'epoch': epoch + 1, 'loss': total / len(perm), 'val_top1': acc, 'val_top5': acc5})
    if acc > best: best, best_state = acc, {k: v.detach().clone() for k, v in model.state_dict().items()}
    print(f'epoch {epoch + 1:3d}  loss {total / len(perm):.3f}  val top1 {acc:.3f}  top5 {acc5:.3f}  ({time.time() - t0:.0f}s)')
model.load_state_dict(best_state)
print('best held-out top-1:', round(best, 4))
""")

md("## Evaluate, export, and write test vectors")
code(r"""
acc, acc5, val_probs = evaluate(va_idx)
pred = val_probs.argmax(-1).numpy(); truth = Y[va_idx.cpu().numpy()]
per_sign = {labels[c]: float((pred[truth == c] == c).mean()) for c in range(len(labels)) if (truth == c).any()}
conf = {}
for t_, p_ in zip(truth, pred):
    if t_ != p_: conf[f'{labels[t_]} -> {labels[p_]}'] = conf.get(f'{labels[t_]} -> {labels[p_]}', 0) + 1
metrics = {
    'held_out_signers': [int(p) for p in val_parts], 'val_clips': int(len(va_idx)),
    'val_top1': acc, 'val_top5': acc5, 'epochs': EPOCHS, 'smoke': SMOKE,
    'worst_signs': sorted(per_sign.items(), key=lambda kv: kv[1])[:20],
    'top_confusions': sorted(conf.items(), key=lambda kv: -kv[1])[:20],
    'history': history, 'torch': torch.__version__, 'coremltools': CT_VERSION,
}
json.dump(metrics, open(f'{OUT}/metrics.json', 'w'), indent=1)
print(json.dumps({k: metrics[k] for k in ['val_top1', 'val_top5', 'val_clips']}, indent=1))

model = model.eval().cpu()
torch.save(model.state_dict(), f'{OUT}/model_state.pt')
torch.jit.trace(WithSoftmax(model), torch.zeros(1, T, FEATURES)).save(f'{OUT}/model_traced.pt')
EXPORTED = export_coreml(model, f'{OUT}/OSB-ASL.mlpackage')

# Test vectors: raw frames (OSB coordinates, already 32 frames so resampling is the identity),
# the reference features, and the trained model's prediction. The Swift tests replay these.
rng = np.random.default_rng(1)
vec = []
model.eval().cpu()
for i in rng.choice(va_idx.cpu().numpy(), size=min(16, len(va_idx)), replace=False):
    # Round first, so the stored features are exactly those of the stored (6-decimal) inputs.
    r = resample_indices(LENS[i])
    raw = np.round(RAW[i, :LENS[i]].astype(np.float64)[r], 6)
    faces = [None if np.isnan(f).any() else f for f in np.round(FACE[i, :LENS[i]].astype(np.float64)[r], 6)]
    frames = [[h for h in f if hand_present(h)] for f in raw]
    feats = sample_features(frames, faces)
    with torch.no_grad():
        p = torch.softmax(model(torch.from_numpy(feats)[None]), -1)[0].numpy()
    top = np.argsort(-p)[:5]
    js = lambda h: [[None if np.isnan(v) else round(float(v), 6) for v in pt] for pt in h]
    vec.append({
        'sign': labels[Y[i]],
        'frames': [[js(h) for h in f] for f in frames],
        'faces': [None if f is None else js(f) for f in faces],
        'features': np.round(feats, 6).tolist(),
        'top5': [[labels[k], round(float(p[k]), 5)] for k in top],
    })
json.dump({'T': T, 'features': FEATURES, 'vectors': vec}, open(f'{OUT}/testvectors.json', 'w'))

with zipfile.ZipFile(f'{OUT}/osb_asl_model.zip', 'w', zipfile.ZIP_DEFLATED) as z:
    for root, _, files in os.walk(f'{OUT}/OSB-ASL.mlpackage'):
        for f in files:
            full = os.path.join(root, f); z.write(full, os.path.relpath(full, OUT))
    # model_state.pt always ships, so a failed export here can be redone on a Mac.
    for f in ['labels.json', 'testvectors.json', 'metrics.json', 'model_state.pt']:
        z.write(f'{OUT}/{f}', f)
print('Core ML model included.' if EXPORTED else 'No Core ML model: convert model_state.pt on a Mac.')
print('Done. Download osb_asl_model.zip from the Output tab.',
      f'{os.path.getsize(f"{OUT}/osb_asl_model.zip") / 1e6:.1f} MB')
""")

nb = {
    "cells": [
        {"cell_type": t, "metadata": {}, "source": s.splitlines(keepends=True),
         **({"outputs": [], "execution_count": None} if t == "code" else {})}
        for t, s in cells
    ],
    "metadata": {
        "kernelspec": {"display_name": "Python 3", "language": "python", "name": "python3"},
        "language_info": {"name": "python"},
        "kaggle": {"accelerator": "gpu", "isInternetEnabled": True},
    },
    "nbformat": 4, "nbformat_minor": 5,
}
(here / "osb_asl_train.ipynb").write_text(json.dumps(nb, indent=1))
print("wrote osb_asl_train.ipynb with", len(cells), "cells")
