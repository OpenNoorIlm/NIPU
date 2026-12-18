# NIPU scale training: 1K -> 2K -> run

Board: Tang Primer 20K (GW2A-18C), UART 115200, 2026-12-18

Task: 4 categorical features (16-dim one-hot) -> 4 classes, 240 samples.
The model is a 4-hidden-layer MLP trained with SGD in numpy; growth is
net2wider (duplicate units + noise); inference runs on NIPU with every
layer tiled into 4x4 block products (dynamic 16-bit operand scaling).

| stage | parameters | train acc | test acc |
|---|---|---|---|
| 1K trained | 884 | 0.60 | 0.38 |
| grown + fine-tuned | 1380 | 0.83 | 0.48 |

- first-stage loss: 1.4155 -> 0.8197
- fine-tune loss:   0.9089 -> 0.5532
- NIPU inference: 164 block products, 9.8 s, max |hardware - numpy| = 64456.6396, prediction agreement 75%
