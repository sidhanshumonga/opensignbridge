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
`osb_features.py`. Core ML export runs in its own process; if it fails, training still finishes and
`model_state.pt` in the zip can be converted on a Mac. Set `SMOKE = True` in the first cell for a quick
end-to-end check on 2,000 clips.

## What the model does and doesn't do

- Input: 32 frames × 103 features: 86 from **hand** landmarks, plus 17 that place the wrist and
  thumb, index and middle fingertips relative to the face (nose and eyes, measured in eye-widths). The
  face points matter because many signs differ mainly in *where* they're made: at the chin, the
  forehead, the cheek. OSB computes the same features from Apple Vision on the Mac. The face points
  are averages of a few MediaPipe face-mesh points chosen to match what Vision reports, and training
  jitters them so small differences between the two trackers don't matter.
- First run, hands only (Dec 2026): 46% top-1 / 68% top-5 on two held-out signers. The worst signs
  were the ones made at the face (chin, mouth, nose, cheek), which is why face points were added.
- Output: probabilities over the dataset's 250 signs, which are everyday vocabulary (it was collected
  for a children's ASL learning game), not a computer-command vocabulary. Only some overlap with
  OSB's ASL starter pack; the rest still uses the signer's own recordings.
- Accuracy is reported on signers held out from training (`metrics.json`), which is the honest number
  for a new user. Expect it to be lower on a Mac webcam than on the phone videos it was trained on.
