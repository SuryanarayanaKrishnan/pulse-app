# Speech model used by Pulse

These three files are the int8 Zipformer transducer trained on GigaSpeech, unchanged, from the
k2-fsa sherpa-onnx release `asr-models/sherpa-onnx-zipformer-gigaspeech-2023-12-12`
(https://github.com/k2-fsa/sherpa-onnx/releases/tag/asr-models), as downloaded and tested
before the upstream archive's encoder was replaced on 2026-12-23.

| File in Pulse | File in the upstream archive | SHA-256 |
|---|---|---|
| encoder.int8.onnx | encoder-epoch-30-avg-1.int8.onnx | d3eff4b1bd747bd781a47966795988539227d05638524b0313f26d3a166962d7 |
| decoder.int8.onnx | decoder-epoch-30-avg-1.int8.onnx | 2b0580feb757696fa929922670b7126aaee609630349a1809fd5a2aee926d56e |
| joiner.int8.onnx | joiner-epoch-30-avg-1.int8.onnx | 80160e45cca71dd52f6b0a6d3d12be18126f5308b2d4ba03f001300fea377c64 |

Copyright the k2-fsa / Next-gen Kaldi authors. Licensed under the Apache License, Version 2.0
(LICENSE-Apache-2.0.txt). Redistributed without modification; no change was made to the files.
