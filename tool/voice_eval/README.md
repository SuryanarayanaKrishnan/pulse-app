# Choosing Pulse's on-device speech model (6 Dec 2026)

Scripts that picked the model in `lib/features/voice/offline_asr.dart`.

- `sentences.tsv`: 40 payment sentences people say in the UAE, with the
  amount, merchant and split each should give.
- `gen.py` (+ `lex.py`, `norm.py`): speaks each sentence in 10 voices (Kokoro
  TTS: US, UK and Indian English, men and women), clean and with cafe-like
  noise at 10 dB SNR: 800 clips. Needs `pip install sherpa-onnx soundfile scipy`.
- `evalasr.py <model>`: runs a sherpa-onnx model over the clips.
- `wer.py`: word error rate. `score_test.dart.txt`: copy into `test/` to score
  "payment parsed right" with the app's own parser.

Results (payments fully right out of 800, with the person's merchants as
parser hints; WER on clean clips):

| model | size | speed (RTF, 4 CPU) | payments right | WER |
|---|---|---|---|---|
| Zipformer GigaSpeech int8 + hotwords (chosen) | 73 MB | 0.03 | 670 (84%) | 18% |
| Parakeet TDT 0.6B v2 int8 | 650 MB | 0.15 | 626 (78%) | - |
| Parakeet TDT 110M int8 | 136 MB | 0.03 | 611 (76%) | 19% |
| Moonshine base (v2, quantized) | 140 MB | 0.04 | 559 (70%) | 20% |
| Whisper base.en int8 | 160 MB | 0.08 | 547 (68%) | 22% |
| Moonshine tiny (v2, quantized) | 43 MB | 0.02 | 453 (57%) | 29% |
| Whisper tiny.en int8 | 103 MB | 0.05 | 503 (63%) | 24% |

Synthetic voices say some names oddly (espeak guesses "DEWA", "ADNOC"), so
real speech should do at least as well; a real phone in a noisy place is the
one thing these clips cannot promise.
