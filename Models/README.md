# Models

## OSB-ASL.mlpackage

The pretrained ASL sign recognizer. **Switched off in the app** (turn it on with
`defaults write org.opensignbridge.OpenSignBridge experimentalASLModel -bool true`): in live tests on a
MacBook webcam it got none of 12 signs right, though it rejected all of them rather than guessing. Trained by [`training/asl`](../training/asl)
on hand and face landmarks.

- **Precision:** float32. (The notebook's first exports used Core ML's default half precision, which
  drifted from PyTorch by up to 0.03 in probability and flipped close calls.)
- **Input:** `features`, 1 × 32 × 103 float32: 32 frames of OSB's features (`Sources/OSBCore/ASLFeatures.swift`).
- **Output:** probabilities over the dataset's 250 signs.
- **Accuracy:** on two signers it never saw in training (7,533 clips), the top guess was right 54.1% of
  the time and the right sign was in the top 5 73.9% of the time. Much less on a Mac webcam, so far.
- **When turned on:** only the 12 signs that are also in OSB's ASL pack are used (`ASLModel.packGlosses`),
  only when the model is confident, and the signer's own recordings always take priority. Nothing is
  sent without confirmation.

### Data and license

Trained on the [Isolated Sign Language Recognition](https://www.kaggle.com/competitions/asl-signs)
dataset by Google, with PopSign (Georgia Tech) and the Deaf Professional Arts Network, licensed
CC BY 4.0. No dataset files are included here.

To replace the model, run the notebook, then copy `OSB-ASL.mlpackage` from its zip into this folder.
