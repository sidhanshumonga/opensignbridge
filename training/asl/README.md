# Training OSB's ASL recogniser

`osb_asl_train.ipynb` trains a small sign classifier on Kaggle's
[Google – Isolated Sign Language Recognition](https://www.kaggle.com/competitions/asl-signs) data
(250 ASL signs recorded by Deaf signers, as MediaPipe landmarks) and exports a Core ML model for the
app. The data stays on Kaggle; only the trained model (a few MB) is downloaded.

## Files

| File | What it is |
|---|---|
| `osb_features.py` | The model's input features. Single source of truth: pasted into the notebook, ported line for line to Swift (`ASLFeatures.swift`). |
| `build_notebook.py` | Generates the notebook. Edit this, not the `.ipynb`, then run `python3 build_notebook.py`. |
| `osb_asl_train.ipynb` | The Kaggle notebook. |

## Running it

1. Accept the [competition rules](https://www.kaggle.com/competitions/asl-signs/rules), and check the
   data licence there before using the model in a release.
2. On Kaggle: *Create → New Notebook → File → Import Notebook*, and upload `osb_asl_train.ipynb`.
3. *Add Input → Competitions → asl-signs*.
4. *Settings*: Accelerator **GPU**, Internet **On** (needs a phone-verified account).
5. *Save Version → Save & Run All*. About 30–60 minutes; the tab can be closed.
6. From the saved version's *Output* tab, download `osb_asl_model.zip`.

The notebook stops early, before spending GPU time, if the GPU feature code disagrees with
`osb_features.py` or if Core ML export fails. Set `SMOKE = True` in the first cell for a quick
end-to-end check on 2,000 clips.

## What the model does and doesn't do

- Input: 32 frames × 86 features from **hand** landmarks (no face or body yet), the same features OSB
  computes from Apple Vision on the Mac.
- Output: probabilities over the dataset's 250 signs, which are everyday vocabulary (it was collected
  for a children's ASL learning game), not a computer-command vocabulary. Only some overlap with
  OSB's ASL starter pack; the rest still uses the signer's own recordings.
- Accuracy is reported on signers held out from training (`metrics.json`), which is the honest number
  for a new user. Expect it to be lower on a Mac webcam than on the phone videos it was trained on.
