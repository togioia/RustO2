# Benchmark summary

Raw runs: 158. Values are the median over repetitions; the range is the min-max across those repetitions.

## Cold start

| Process | Median ms to ready | Range | Idle RSS (MiB) |
|---|---|---|---|
| rusto2-is | 7.0 | 6-8 | 4.33 |
| rusto2-gw | 7.0 | 6-10 | 7.93 |
| rusto2-gw-minimal | 6.5 | 6-7 | 6.78 |

## Closed-loop sweep

| Scenario | Conns | Req/s | Range | p50 ms | p99 ms | p99.9 ms |
|---|---|---|---|---|---|---|
| direct | 1 | 4 645 | 4638-5876 | 0.20 | 0.34 | 0.46 |
| direct | 8 | 17 641 | 16115-17792 | 0.40 | 1.29 | 2.40 |
| direct | 32 | 18 381 | 17865-18531 | 1.50 | 5.36 | 7.18 |
| direct | 64 | 18 364 | 17983-18408 | 2.98 | 10.72 | 14.40 |
| direct | 128 | 17 639 | 14545-17679 | 6.30 | 23.17 | 30.00 |
| direct | 256 | 17 052 | 16734-17184 | 14.24 | 41.55 | 64.38 |
| gateway-anon | 1 | 2 116 | 2098-2203 | 0.47 | 0.64 | 0.82 |
| gateway-anon | 8 | 9 028 | 8950-9579 | 0.78 | 2.33 | 5.12 |
| gateway-anon | 32 | 13 233 | 12880-13306 | 2.17 | 6.46 | 9.27 |
| gateway-anon | 64 | 13 129 | 12964-13277 | 4.34 | 13.43 | 18.66 |
| gateway-anon | 128 | 12 709 | 12561-12764 | 8.97 | 28.69 | 36.46 |
| gateway-anon | 256 | 12 630 | 12623-12832 | 19.13 | 48.72 | 61.54 |
| gateway-jwt | 1 | 1 750 | 1714-1761 | 0.56 | 0.79 | 1.22 |
| gateway-jwt | 8 | 7 921 | 7846-8081 | 0.91 | 2.35 | 4.90 |
| gateway-jwt | 32 | 10 163 | 9947-10269 | 3.01 | 7.18 | 10.39 |
| gateway-jwt | 64 | 9 577 | 4816-10159 | 6.39 | 14.94 | 23.29 |
| gateway-jwt | 128 | 9 964 | 9194-10119 | 12.48 | 26.89 | 36.13 |
| gateway-jwt | 256 | 9 454 | 8959-10015 | 26.39 | 51.41 | 69.72 |
| gateway-self | 1 | 7 834 | 7819-7966 | 0.12 | 0.20 | 0.26 |
| gateway-self | 8 | 33 187 | 32974-33555 | 0.22 | 0.53 | 0.89 |
| gateway-self | 32 | 53 536 | 47258-53652 | 0.48 | 4.03 | 7.52 |
| gateway-self | 64 | 54 091 | 53053-54763 | 1.09 | 4.46 | 8.59 |
| gateway-self | 128 | 53 502 | 52960-53995 | 2.31 | 5.12 | 8.00 |
| gateway-self | 256 | 51 118 | 50162-52034 | 4.79 | 11.08 | 15.52 |

## Feature matrix (64 connections, 10 s)

| Scenario | Req/s | p50 ms | p99 ms | p99.9 ms | CPU us/req | GW RSS MiB |
|---|---|---|---|---|---|---|
| artifact-apim | 9 382 | 6.682 | 12.677 | 20.340 | 421.8 | 16.2 |
| artifact-synapse | 8 947 | 6.855 | 17.567 | 25.867 | 446.5 | 14.0 |
| artifact-synapse-call | 9 113 | 6.869 | 13.039 | 20.770 | 434.6 | 16.2 |
| direct | 17 702 | 3.057 | 11.628 | 16.891 | - | - |
| gateway-anon | 12 712 | 4.445 | 13.972 | 20.018 | 257.5 | 16.4 |
| gateway-jwt | 9 913 | 6.221 | 13.745 | 21.626 | 396.5 | 16.0 |
| gateway-jwt-introspect | 10 103 | 6.147 | 12.620 | 20.275 | 388.7 | 17.1 |
| gateway-self | 50 758 | 1.186 | 3.766 | 8.394 | 77.6 | 19.3 |

## Identity server (32 connections)

| Scenario | Req/s | p50 ms | p99 ms | p99.9 ms | CPU us/req | IS RSS MiB |
|---|---|---|---|---|---|---|
| jwks | 61 253 | 0.425 | 3.940 | 8.252 | 31.0 | 5.1 |
| token-issue | 12 350 | 2.486 | 4.834 | 5.880 | 161.5 | 5.1 |

## Open-loop (fixed arrival rate)

| Scenario | Target req/s | Achieved | p50 ms | p99 ms | p99.9 ms | max ms | CPU us/req |
|---|---|---|---|---|---|---|---|
| direct | 2000 | 2 000 | 0.56 | 0.87 | 1.16 | 2.81 | - |
| direct | 5000 | 4 999 | 0.52 | 1.10 | 1.60 | 4.59 | - |
| direct | 10000 | 9 997 | 0.68 | 3.16 | 25.94 | 34.13 | - |
| gateway-jwt | 2000 | 1 999 | 0.86 | 1.50 | 1.83 | 3.83 | 377.0 |
| gateway-jwt | 5000 | 4 999 | 0.94 | 2.43 | 8.33 | 12.82 | 350.0 |
| gateway-jwt | 10000 | 9 763 | 352.64 | 504.20 | 510.33 | 517.35 | 404.8 |

## Quota backend at saturation (64 connections)

| Scenario | Req/s | p50 ms | p99 ms | CPU us/req |
|---|---|---|---|---|
| gateway-jwt-memory-quota | 9 998 | 6.180 | 13.268 | 393.0 |
| gateway-jwt-redis-quota | 8 386 | 6.885 | 20.907 | 417.8 |

## Quota backend at a fixed 5 000 req/s

| Scenario | Achieved | p50 ms | p95 ms | p99 ms | p99.9 ms |
|---|---|---|---|---|---|
| gateway-jwt-memory-quota | 4 999 | 1.015 | 1.990 | 5.169 | 17.140 |
| gateway-jwt-redis-quota | 4 999 | 2.253 | 4.256 | 7.048 | 12.976 |

## Large-body streaming (16 connections)

| Scenario | Request body | Req/s | p50 ms | p99 ms | GW RSS MiB |
|---|---|---|---|---|---|
| direct-1k | 1 KiB | 18 137 | 0.77 | 2.72 | - |
| gateway-1k | 1 KiB | 9 752 | 1.49 | 4.39 | 11.1 |
| direct-64k | 64 KiB | 17 819 | 0.78 | 2.74 | - |
| gateway-64k | 64 KiB | 9 687 | 1.50 | 4.46 | 11.2 |
| direct-1m | 1 MiB | 17 392 | 0.79 | 2.90 | - |
| gateway-1m | 1 MiB | 9 717 | 1.50 | 4.42 | 11.3 |
| direct-8m | 8 MiB | 16 091 | 0.84 | 3.27 | - |
| gateway-8m | 8 MiB | 9 354 | 1.53 | 4.88 | 11.2 |

## Soak (300 s at 5 000 req/s, 128 connections)

| MIMALLOC_PURGE_DELAY | Req/s | p50 ms | p99 ms | p99.9 ms | max ms | RSS MiB |
|---|---|---|---|---|---|---|
| purge delay 10 s | 5 000 | 0.96 | 11.06 | 98.2 | 212.4 | 15.5-23.3 |
| purge delay 0 (compose default) | 5 000 | 0.95 | 536.62 | 1 305.0 | 1 393.9 | 13.3-20.4 |
