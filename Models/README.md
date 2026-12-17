# Models

## OSB-ASL.mlpackage

The ASL pack enables an experimental preview for OPEN, CLOSE, YES, NO, FIND, FINISH, UP, DOWN, NOW, TOMORROW, WHERE and READ. Turn it off in the app with **Use built-in signs**. The recognizer requires confirmation, even with a saved countdown setting.

The pretrained weights are unchanged. The webcam path adds bilateral wrist motion, fingertip closure and fist movement cues for OPEN, CLOSE, NO and YES. These rules are provisional and can confuse ordinary movements with signs. A conflicting strong model prediction blocks the motion candidate. Other labels use the existing probability and margin checks. Personal templates retain priority.

For an offline comparison, build with `swift build` and use `.build/debug/osb-replay session.json --model Models/OSB-ASL.mlpackage` with and without `--webcam`. Both probes require confirmation. The webcam path uses a shorter 0.5-second release interval in presence mode. Recordings with push-to-sign mode need matching input events. Keep personal sessions private.

- **Precision:** float32. (The notebook's first exports used Core ML's default half precision, which
  drifted from PyTorch by up to 0.03 in probability and flipped close calls.)
- **Input:** `features`, 1 × 32 × 103 float32: 32 frames of OSB's features (`Sources/OSBCore/ASLFeatures.swift`).
- **Output:** probabilities over the dataset's 250 signs.
- **Historical dataset accuracy (not webcam accuracy):** on two signers it never saw in training (7,533 clips), the top guess was right 54.1% of
  the time and the right sign was in the top 5 73.9% of the time. Much less on a Mac webcam, so far.
- **Core ML path:** only the 12 signs that are also in OSB's ASL pack are used (`ASLModel.packGlosses`),
  only when the model is confident, and the signer's own recordings always take priority. Nothing is
  sent without confirmation.

### Data and license

Trained on the [Isolated Sign Language Recognition](https://www.kaggle.com/competitions/asl-signs)
dataset by Google, with PopSign (Georgia Tech) and the Deaf Professional Arts Network, licensed
CC BY 4.0. No dataset files are included here.

To replace the model, run the notebook, then copy `OSB-ASL.mlpackage` from its zip into this folder.
