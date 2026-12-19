# NIPU fine-tuning benchmark

Board: Tang Primer 20K (GW2A-18C), UART 115200, 2026-12-18

Model: 4-4-1 MLP, MSE, SGD, Q6 fixed point, 16-bit integer mode.
Every matmul (forward and both backward products) runs on NIPU;
the host does the activation, the loss and the update. The
activation is one parameterized path selected at runtime - the
same idea as the int/float MAC - so any activation works without
extra hardware.

| activation | pre-trained loss (numpy) | after NIPU fine-tuning |
|---|---|---|
| relu | 0.92204 | 0.91960 |
| leaky | 0.92148 | 0.91919 |
| gelu | 0.95951 | 0.96231 |
| tanh | 0.63261 | 0.60867 |
| sigmoid | 0.96136 | 0.95920 |
| silu | 0.94339 | 0.94286 |
| elu | 0.69160 | 0.67378 |
| softplus | 0.88190 | 0.87957 |
| mish | 0.91964 | 0.91926 |
| swish_1.7 | 0.95867 | 0.96130 |
| gaussian | 0.83453 | 0.83920 |
| softsign | 0.80413 | 0.78958 |
| bent | 0.57499 | 0.55520 |
| sine_mix | 0.74541 | 0.75099 |

## Loss per fine-tuning epoch

| epoch | relu | leaky | gelu | tanh | sigmoid | silu | elu | softplus | mish | swish_1.7 | gaussian | softsign | bent | sine_mix |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 0 | 0.92136 | 0.92079 | 0.96000 | 0.62843 | 0.96100 | 0.94338 | 0.68837 | 0.88096 | 0.91954 | 0.95913 | 0.83506 | 0.80212 | 0.57136 | 0.74520 |
| 1 | 0.92090 | 0.92043 | 0.96047 | 0.62449 | 0.96064 | 0.94335 | 0.68521 | 0.87982 | 0.91946 | 0.95958 | 0.83585 | 0.79959 | 0.56788 | 0.74655 |
| 2 | 0.92058 | 0.92018 | 0.96094 | 0.62022 | 0.96027 | 0.94332 | 0.68211 | 0.87913 | 0.91938 | 0.96003 | 0.83666 | 0.79717 | 0.56453 | 0.74801 |
| 3 | 0.92025 | 0.91985 | 0.96139 | 0.61572 | 0.95991 | 0.94329 | 0.67907 | 0.87807 | 0.91933 | 0.96046 | 0.83749 | 0.79461 | 0.56132 | 0.74761 |
| 4 | 0.91993 | 0.91952 | 0.96183 | 0.61215 | 0.95955 | 0.94289 | 0.67672 | 0.87859 | 0.91929 | 0.96089 | 0.83834 | 0.79213 | 0.55818 | 0.74926 |
| 5 | 0.91960 | 0.91919 | 0.96231 | 0.60867 | 0.95920 | 0.94286 | 0.67378 | 0.87957 | 0.91926 | 0.96130 | 0.83920 | 0.78958 | 0.55520 | 0.75099 |

NIPU 4x4 products: 420, 27.0 s total (64 ms each), max |NIPU - numpy| = 2.9114 (Q6 quantum 0.0039)

