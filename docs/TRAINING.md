# NIPU fine-tuning benchmark

Board: Tang Primer 20K (GW2A-18C), UART 115200, 2026-12-17

Model: 4-4-1 MLP, MSE, SGD, Q6 fixed point, 16-bit integer mode.
Every matmul (forward and both backward products) runs on NIPU;
the host does the activation, the loss and the update. The
activation is one parameterized path selected at runtime - the
same idea as the int/float MAC - so any activation works without
extra hardware.

| activation | pre-trained loss (numpy) | after NIPU fine-tuning |
|---|---|---|
| relu | 0.01156 | 0.20412 |
| leaky | 0.01106 | 0.09924 |
| gelu | 0.05676 | 0.12256 |
| tanh | 0.00074 | 0.04365 |
| sigmoid | 0.63131 | 0.81804 |
| silu | 0.04013 | 0.08294 |
| elu | 0.00018 | 0.05501 |
| softplus | 0.00623 | 0.54131 |
| mish | 0.00437 | 0.05850 |
| swish_1.7 | 0.05483 | 0.11932 |
| gaussian | 0.77452 | 1.11855 |
| softsign | 0.00870 | 0.04774 |
| bent | 0.00004 | 0.05464 |
| sine_mix | 0.77358 | 0.80368 |

## Loss per fine-tuning epoch

| epoch | relu | leaky | gelu | tanh | sigmoid | silu | elu | softplus | mish | swish_1.7 | gaussian | softsign | bent | sine_mix |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 0 | 0.01278 | 0.01328 | 0.05620 | 0.00173 | 0.63984 | 0.03966 | 0.00127 | 0.01284 | 0.00708 | 0.05594 | 0.80358 | 0.01114 | 0.00167 | 0.77695 |
| 1 | 0.03606 | 0.02481 | 0.06655 | 0.00160 | 0.66141 | 0.04480 | 0.00626 | 0.08744 | 0.01342 | 0.06502 | 0.85367 | 0.01354 | 0.00662 | 0.78104 |
| 2 | 0.07771 | 0.04044 | 0.07787 | 0.00670 | 0.69254 | 0.05159 | 0.01376 | 0.20644 | 0.02239 | 0.07621 | 0.91399 | 0.01822 | 0.01499 | 0.78594 |
| 3 | 0.13277 | 0.05869 | 0.09089 | 0.01563 | 0.73027 | 0.05954 | 0.02579 | 0.34820 | 0.03555 | 0.08961 | 0.98193 | 0.02603 | 0.02640 | 0.79166 |
| 4 | 0.19856 | 0.07834 | 0.10501 | 0.02810 | 0.77293 | 0.06836 | 0.03891 | 0.49198 | 0.04695 | 0.10412 | 1.05004 | 0.03592 | 0.03769 | 0.79823 |
| 5 | 0.20412 | 0.09924 | 0.12256 | 0.04365 | 0.81804 | 0.08294 | 0.05501 | 0.54131 | 0.05850 | 0.11932 | 1.11855 | 0.04774 | 0.05464 | 0.80368 |

NIPU 4x4 products: 420, 24.7 s total (59 ms each), max |NIPU - numpy| = 2.3784 (Q6 quantum 0.0039)

