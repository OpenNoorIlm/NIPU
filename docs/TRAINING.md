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
| relu | 0.92204 | 0.91818 |
| leaky | 0.92148 | 0.91734 |
| gelu | 0.95951 | 0.95764 |
| tanh | 0.63261 | 0.60954 |
| sigmoid | 0.96136 | 0.95933 |
| silu | 0.94339 | 0.94057 |
| elu | 0.69160 | 0.67322 |
| softplus | 0.88190 | 0.87488 |
| mish | 0.91964 | 0.91587 |
| swish_1.7 | 0.95867 | 0.95679 |
| gaussian | 0.83453 | 0.83579 |
| softsign | 0.80413 | 0.78917 |
| bent | 0.57499 | 0.55486 |
| sine_mix | 0.74541 | 0.74505 |

## Loss per fine-tuning epoch

| epoch | relu | leaky | gelu | tanh | sigmoid | silu | elu | softplus | mish | swish_1.7 | gaussian | softsign | bent | sine_mix |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 0 | 0.92139 | 0.92096 | 0.95918 | 0.62811 | 0.96103 | 0.94293 | 0.68956 | 0.88112 | 0.91898 | 0.95833 | 0.83468 | 0.80203 | 0.57148 | 0.74511 |
| 1 | 0.92073 | 0.92029 | 0.95887 | 0.62384 | 0.96069 | 0.94244 | 0.68606 | 0.87981 | 0.91831 | 0.95802 | 0.83485 | 0.79930 | 0.56803 | 0.74491 |
| 2 | 0.92008 | 0.91910 | 0.95856 | 0.61927 | 0.96035 | 0.94198 | 0.68217 | 0.87889 | 0.91765 | 0.95772 | 0.83505 | 0.79680 | 0.56465 | 0.74480 |
| 3 | 0.91944 | 0.91846 | 0.95825 | 0.61487 | 0.96001 | 0.94149 | 0.67916 | 0.87756 | 0.91717 | 0.95739 | 0.83527 | 0.79431 | 0.56132 | 0.74479 |
| 4 | 0.91880 | 0.91797 | 0.95794 | 0.61141 | 0.95967 | 0.94105 | 0.67618 | 0.87622 | 0.91652 | 0.95709 | 0.83552 | 0.79174 | 0.55806 | 0.74487 |
| 5 | 0.91818 | 0.91734 | 0.95764 | 0.60954 | 0.95933 | 0.94057 | 0.67322 | 0.87488 | 0.91587 | 0.95679 | 0.83579 | 0.78917 | 0.55486 | 0.74505 |

NIPU 4x4 products: 420, 26.8 s total (64 ms each), max |NIPU - numpy| = 1.3624 (Q6 quantum 0.0039)

