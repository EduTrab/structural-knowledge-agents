## X2 exchangeability (predicting repeat 2; lower log loss is better)

|           |   same |   other1 |   other_mean |   task_only |   acc_same |   acc_other1 |
|:----------|-------:|---------:|-------------:|------------:|-----------:|-------------:|
| all cells |  0.467 |    0.488 |        0.323 |       0.505 |      0.823 |         0.81 |

## X1 nested logistic models, 3 x 5-fold CV log loss (vs_previous: paired change from the row above)

| model              |   cv_logloss |    se |   vs_previous |   vs_previous_se |
|:-------------------|-------------:|------:|--------------:|-----------------:|
| M0 task+model      |        0.322 | 0.006 |       nan     |          nan     |
| M1 +arm            |        0.322 | 0.006 |        -0     |            0.001 |
| M2 +arm:model      |        0.324 | 0.006 |         0.002 |            0.001 |
| M3 +task:model     |        0.308 | 0.006 |        -0.016 |            0.001 |
| M4 +task:arm       |        0.309 | 0.006 |         0     |            0.001 |
| M5 +task:arm:model |        0.31  | 0.007 |         0.001 |            0     |

## X3 Jaccard of solved-task sets

| kind                          |   count |   mean |   median |
|:------------------------------|--------:|-------:|---------:|
| other model, other arm        |    3096 |  0.372 |    0.381 |
| other model, same arm         |     528 |  0.369 |    0.387 |
| same model, other arm         |     516 |  0.513 |    0.5   |
| same model, same arm (repeat) |      45 |  0.551 |    0.533 |

## X3 nearest neighbour

|                                  |   value |
|:---------------------------------|--------:|
| runs                             |  92     |
| nn_same_model                    |   0.489 |
| nn_same_arm                      |   0.12  |
| nn_same_arm_given_same_model     |   0.133 |
| chance_same_arm_given_same_model |   0.082 |

## X4 moderators (task-cluster bootstrap 95% CI)

| contrast   | feature              | kind             |   estimate |     lo |     hi | excl0   |   n_true |
|:-----------|:---------------------|:-----------------|-----------:|-------:|-------:|:--------|---------:|
| L-A        | n_targets            | spearman         |      0.055 | -0.043 |  0.157 | False   |      nan |
| L-A        | callers              | spearman         |     -0.017 | -0.131 |  0.098 | False   |      nan |
| L-A        | calls                | spearman         |      0.047 | -0.06  |  0.151 | False   |      nan |
| L-A        | writes               | spearman         |      0.075 | -0.037 |  0.173 | False   |      nan |
| L-A        | struct_chars         | spearman         |      0.05  | -0.06  |  0.155 | False   |      nan |
| L-A        | n_files              | spearman         |      0.018 | -0.061 |  0.108 | False   |      nan |
| L-A        | n_hunks              | spearman         |      0.085 | -0.025 |  0.182 | False   |      nan |
| L-A        | churn                | spearman         |     -0.01  | -0.133 |  0.114 | False   |      nan |
| L-A        | issue_len            | spearman         |      0.054 | -0.046 |  0.135 | False   |      nan |
| L-A        | issue_names_function | diff(true-false) |     -0.04  | -0.102 |  0.022 | False   |       84 |
| L-A        | issue_names_file     | diff(true-false) |     -0.009 | -0.132 |  0.106 | False   |       35 |
| L-A        | has_code             | diff(true-false) |      0.011 | -0.049 |  0.07  | False   |      140 |
| B-A        | n_targets            | spearman         |     -0.046 | -0.156 |  0.068 | False   |      nan |
| B-A        | callers              | spearman         |     -0.102 | -0.219 |  0.025 | False   |      nan |
| B-A        | calls                | spearman         |     -0.111 | -0.217 |  0.002 | False   |      nan |
| B-A        | writes               | spearman         |     -0.054 | -0.168 |  0.068 | False   |      nan |
| B-A        | struct_chars         | spearman         |     -0.127 | -0.241 |  0.001 | False   |      nan |
| B-A        | n_files              | spearman         |     -0.025 | -0.12  |  0.08  | False   |      nan |
| B-A        | n_hunks              | spearman         |     -0.035 | -0.172 |  0.093 | False   |      nan |
| B-A        | churn                | spearman         |     -0.013 | -0.149 |  0.111 | False   |      nan |
| B-A        | issue_len            | spearman         |      0.059 | -0.038 |  0.148 | False   |      nan |
| B-A        | issue_names_function | diff(true-false) |     -0.028 | -0.098 |  0.04  | False   |       84 |
| B-A        | issue_names_file     | diff(true-false) |      0.04  | -0.093 |  0.143 | False   |       35 |
| B-A        | has_code             | diff(true-false) |      0.014 | -0.062 |  0.075 | False   |      140 |
| C-A        | n_targets            | spearman         |      0.018 | -0.091 |  0.135 | False   |      nan |
| C-A        | callers              | spearman         |     -0.022 | -0.142 |  0.1   | False   |      nan |
| C-A        | calls                | spearman         |     -0.068 | -0.2   |  0.062 | False   |      nan |
| C-A        | writes               | spearman         |     -0.054 | -0.187 |  0.076 | False   |      nan |
| C-A        | struct_chars         | spearman         |     -0.052 | -0.168 |  0.057 | False   |      nan |
| C-A        | n_files              | spearman         |     -0.027 | -0.109 |  0.056 | False   |      nan |
| C-A        | n_hunks              | spearman         |      0.01  | -0.112 |  0.136 | False   |      nan |
| C-A        | churn                | spearman         |      0.027 | -0.102 |  0.146 | False   |      nan |
| C-A        | issue_len            | spearman         |      0.023 | -0.1   |  0.146 | False   |      nan |
| C-A        | issue_names_function | diff(true-false) |     -0.01  | -0.083 |  0.065 | False   |       84 |
| C-A        | issue_names_file     | diff(true-false) |     -0.029 | -0.116 |  0.106 | False   |       35 |
| C-A        | has_code             | diff(true-false) |     -0.061 | -0.128 |  0.006 | False   |      140 |
| B-L        | n_targets            | spearman         |     -0.123 | -0.242 | -0     | True    |      nan |
| B-L        | callers              | spearman         |     -0.066 | -0.199 |  0.067 | False   |      nan |
| B-L        | calls                | spearman         |     -0.161 | -0.262 | -0.055 | True    |      nan |
| B-L        | writes               | spearman         |     -0.132 | -0.228 | -0.02  | True    |      nan |
| B-L        | struct_chars         | spearman         |     -0.179 | -0.284 | -0.058 | True    |      nan |
| B-L        | n_files              | spearman         |     -0.049 | -0.164 |  0.057 | False   |      nan |
| B-L        | n_hunks              | spearman         |     -0.123 | -0.259 |  0.037 | False   |      nan |
| B-L        | churn                | spearman         |     -0.009 | -0.151 |  0.13  | False   |      nan |
| B-L        | issue_len            | spearman         |      0.015 | -0.108 |  0.142 | False   |      nan |
| B-L        | issue_names_function | diff(true-false) |      0.012 | -0.057 |  0.083 | False   |       84 |
| B-L        | issue_names_file     | diff(true-false) |      0.049 | -0.027 |  0.151 | False   |       35 |
| B-L        | has_code             | diff(true-false) |      0.004 | -0.076 |  0.08  | False   |      140 |
| C-L        | n_targets            | spearman         |     -0.054 | -0.203 |  0.097 | False   |      nan |
| C-L        | callers              | spearman         |     -0.022 | -0.174 |  0.149 | False   |      nan |
| C-L        | calls                | spearman         |     -0.111 | -0.242 |  0.04  | False   |      nan |
| C-L        | writes               | spearman         |     -0.126 | -0.252 |  0.033 | False   |      nan |
| C-L        | struct_chars         | spearman         |     -0.11  | -0.247 |  0.047 | False   |      nan |
| C-L        | n_files              | spearman         |     -0.057 | -0.161 |  0.044 | False   |      nan |
| C-L        | n_hunks              | spearman         |     -0.093 | -0.231 |  0.062 | False   |      nan |
| C-L        | churn                | spearman         |      0.03  | -0.11  |  0.171 | False   |      nan |
| C-L        | issue_len            | spearman         |     -0.041 | -0.177 |  0.114 | False   |      nan |
| C-L        | issue_names_function | diff(true-false) |      0.03  | -0.073 |  0.125 | False   |       84 |
| C-L        | issue_names_file     | diff(true-false) |     -0.02  | -0.209 |  0.201 | False   |       35 |
| C-L        | has_code             | diff(true-false) |     -0.071 | -0.145 |  0.004 | False   |      140 |
| O-A        | n_targets            | spearman         |      0.068 | -0.04  |  0.175 | False   |      nan |
| O-A        | callers              | spearman         |     -0.053 | -0.173 |  0.076 | False   |      nan |
| O-A        | calls                | spearman         |     -0.056 | -0.182 |  0.07  | False   |      nan |
| O-A        | writes               | spearman         |     -0.027 | -0.148 |  0.087 | False   |      nan |
| O-A        | struct_chars         | spearman         |     -0.033 | -0.15  |  0.075 | False   |      nan |
| O-A        | n_files              | spearman         |      0.011 | -0.078 |  0.096 | False   |      nan |
| O-A        | n_hunks              | spearman         |      0.055 | -0.068 |  0.149 | False   |      nan |
| O-A        | churn                | spearman         |      0.023 | -0.125 |  0.148 | False   |      nan |
| O-A        | issue_len            | spearman         |      0.012 | -0.126 |  0.123 | False   |      nan |
| O-A        | issue_names_function | diff(true-false) |     -0.05  | -0.135 |  0.026 | False   |       84 |
| O-A        | issue_names_file     | diff(true-false) |      0.014 | -0.101 |  0.121 | False   |       35 |
| O-A        | has_code             | diff(true-false) |     -0.029 | -0.121 |  0.062 | False   |      140 |
| OC-O       | n_targets            | spearman         |     -0.01  | -0.115 |  0.094 | False   |      nan |
| OC-O       | callers              | spearman         |      0.045 | -0.074 |  0.149 | False   |      nan |
| OC-O       | calls                | spearman         |     -0.064 | -0.164 |  0.043 | False   |      nan |
| OC-O       | writes               | spearman         |     -0.065 | -0.155 |  0.024 | False   |      nan |
| OC-O       | struct_chars         | spearman         |     -0.041 | -0.158 |  0.055 | False   |      nan |
| OC-O       | n_files              | spearman         |      0.06  | -0.027 |  0.146 | False   |      nan |
| OC-O       | n_hunks              | spearman         |     -0.009 | -0.128 |  0.108 | False   |      nan |
| OC-O       | churn                | spearman         |     -0.038 | -0.158 |  0.08  | False   |      nan |
| OC-O       | issue_len            | spearman         |      0.001 | -0.129 |  0.129 | False   |      nan |
| OC-O       | issue_names_function | diff(true-false) |      0.048 | -0.028 |  0.134 | False   |       84 |
| OC-O       | issue_names_file     | diff(true-false) |      0.08  | -0.042 |  0.249 | False   |       35 |
| OC-O       | has_code             | diff(true-false) |      0.039 | -0.036 |  0.12  | False   |      140 |

## X5 cost

| model       | arm   |   rate |   mtok |   steps |   tok_vs_A |   gain_vs_A |   resolved_per_mtok |   A_pass_at_2 |
|:------------|:------|-------:|-------:|--------:|-----------:|------------:|--------------------:|--------------:|
| devstral24b | A     |  0.367 |  1.135 |  64.633 |      1     |       0     |               0.323 |         0.433 |
| devstral24b | B     |  0.317 |  1.317 |  88.95  |      1.16  |      -0.05  |               0.24  |         0.433 |
| devstral24b | C     |  0.4   |  1.281 |  87.083 |      1.128 |       0.033 |               0.312 |         0.433 |
| devstral24b | L     |  0.35  |  1.262 |  87.617 |      1.111 |      -0.017 |               0.277 |         0.433 |
| gemma4_12b  | A     |  0.133 |  1.836 |  66.067 |      1     |       0     |               0.073 |         0.233 |
| gemma4_12b  | B     |  0.25  |  1.99  |  89.333 |      1.084 |       0.117 |               0.126 |         0.233 |
| gemma4_12b  | C     |  0.217 |  1.926 |  88.15  |      1.049 |       0.083 |               0.113 |         0.233 |
| gemma4_12b  | L     |  0.233 |  1.868 |  85.5   |      1.018 |       0.1   |               0.125 |         0.233 |
| gemma4_31b  | A     |  0.5   |  0.794 |  43.033 |      1     |       0     |               0.63  |         0.6   |
| gemma4_31b  | B     |  0.6   |  0.905 |  58.25  |      1.14  |       0.1   |               0.663 |         0.6   |
| gemma4_31b  | C     |  0.55  |  0.891 |  59.767 |      1.122 |       0.05  |               0.617 |         0.6   |
| gemma4_31b  | L     |  0.617 |  0.896 |  60.333 |      1.128 |       0.117 |               0.688 |         0.6   |
| gptoss120b  | A     |  0.267 |  0.705 |  41.717 |      1     |       0     |               0.378 |         0.367 |
| gptoss120b  | B     |  0.317 |  0.852 |  65.233 |      1.209 |       0.05  |               0.372 |         0.367 |
| gptoss120b  | C     |  0.283 |  0.813 |  64.167 |      1.153 |       0.017 |               0.349 |         0.367 |
| gptoss120b  | L     |  0.25  |  0.818 |  64.617 |      1.16  |      -0.017 |               0.306 |         0.367 |
| ministral8b | A     |  0.117 |  0.959 |  66.2   |      1     |       0     |               0.122 |         0.2   |
| ministral8b | B     |  0.05  |  1.207 |  87.467 |      1.259 |      -0.067 |               0.041 |         0.2   |
| ministral8b | C     |  0     |  1.24  |  88.183 |      1.293 |      -0.117 |               0     |         0.2   |
| ministral8b | L     |  0.05  |  1.15  |  85.083 |      1.199 |      -0.067 |               0.043 |         0.2   |
| qwen35_9b   | A     |  0.217 |  1.538 |  65.45  |      1     |       0     |               0.141 |         0.367 |
| qwen35_9b   | B     |  0.383 |  1.715 |  86.233 |      1.115 |       0.167 |               0.224 |         0.367 |
| qwen35_9b   | C     |  0.3   |  1.741 |  87.367 |      1.132 |       0.083 |               0.172 |         0.367 |
| qwen35_9b   | L     |  0.283 |  1.794 |  87.333 |      1.167 |       0.067 |               0.158 |         0.367 |
| qwen38      | A     |  0.6   |  0.59  |  32.85  |      1     |       0     |               1.016 |         0.667 |
| qwen38      | B     |  0.65  |  0.546 |  37.767 |      0.925 |       0.05  |               1.19  |         0.667 |
| qwen38      | C     |  0.617 |  0.675 |  40.833 |      1.143 |       0.017 |               0.914 |         0.667 |
| qwen38      | L     |  0.667 |  0.528 |  36.7   |      0.895 |       0.067 |               1.261 |         0.667 |

## X6 rescued/lost vs permutation null

| arm   |   cells |   rescued |   lost |   net |   null_rescued |   null_lost |   null_net |   p_net |   p_lost_low |
|:------|--------:|----------:|-------:|------:|---------------:|------------:|-----------:|--------:|-------------:|
| L     |     210 |        19 |      3 |    16 |         17.392 |       3.012 |     14.38  |   0.38  |        0.652 |
| B     |     210 |        18 |      0 |    18 |         15.2   |       3.138 |     12.062 |   0.065 |        0.03  |
| C     |     210 |        15 |      1 |    14 |         14.48  |       2.953 |     11.526 |   0.27  |        0.177 |
| O     |     210 |        26 |      2 |    24 |         19.087 |       3.199 |     15.888 |   0.021 |        0.35  |
| OC    |     210 |        26 |      3 |    23 |         16.666 |       4.143 |     12.524 |   0.005 |        0.384 |
| OB    |     120 |        19 |      1 |    18 |         12.5   |       1.986 |     10.514 |   0.011 |        0.39  |

## X6 effects by external task ease

| bin   |   cells |     A |     L |     B |     C |     O |    L-A |   B-A |    C-A |   O-A |
|:------|--------:|------:|------:|------:|------:|------:|-------:|------:|-------:|------:|
| never |      71 | 0.007 | 0.028 | 0.021 | 0.028 | 0.035 |  0.021 | 0.014 |  0.021 | 0.028 |
| ≤.2   |      15 | 0.433 | 0.533 | 0.533 | 0.4   | 0.533 |  0.1   | 0.1   | -0.033 | 0.1   |
| .2-.5 |      69 | 0.413 | 0.406 | 0.442 | 0.391 | 0.464 | -0.007 | 0.029 | -0.022 | 0.051 |
| .5-.8 |      45 | 0.533 | 0.622 | 0.667 | 0.656 | 0.633 |  0.089 | 0.133 |  0.122 | 0.1   |
| >.8   |      10 | 0.65  | 0.75  | 0.7   | 0.65  | 0.75  |  0.1   | 0.05  |  0     | 0.1   |

## X7 behaviour, arm - A within model x task

|    | share_search   | share_read   | share_edit   | share_run    | share_test   | first_edit   | reads_before_edit   | files_read   | edits_count   | verifies_after_edit   | n_cmds       |
|:---|:---------------|:-------------|:-------------|:-------------|:-------------|:-------------|:--------------------|:-------------|:--------------|:----------------------|:-------------|
| L  | -0.028±0.013   | -0.002±0.011 | +0.011±0.015 | +0.011±0.012 | -0.000±0.006 | -1.708±1.151 | -0.626±4.358        | -0.205±0.754 | +0.024±1.372  | -0.002±0.040          | -1.379±4.834 |
| B  | -0.021±0.014   | +0.006±0.011 | +0.004±0.014 | +0.001±0.010 | +0.003±0.006 | -1.527±1.112 | +0.183±4.610        | -0.736±0.793 | -0.298±1.261  | +0.012±0.041          | +1.317±5.276 |
| C  | -0.013±0.014   | -0.002±0.011 | +0.014±0.015 | -0.003±0.011 | -0.003±0.005 | -1.473±1.189 | -1.760±2.753        | +0.062±0.804 | +0.590±1.477  | -0.002±0.036          | +0.100±5.734 |
| O  | -0.056±0.016   | -0.001±0.012 | +0.034±0.017 | +0.008±0.011 | -0.001±0.006 | -3.708±1.542 | -2.119±4.046        | +0.136±0.907 | +3.002±3.345  | +0.017±0.043          | +2.490±6.224 |
| OC | -0.065±0.018   | -0.004±0.012 | +0.040±0.018 | +0.016±0.010 | -0.005±0.006 | -3.875±2.047 | -3.743±3.456        | -0.495±0.838 | +1.550±1.733  | +0.024±0.037          | -4.938±3.546 |
| OB | -0.055±0.018   | -0.003±0.015 | +0.032±0.023 | +0.011±0.014 | -0.005±0.009 | -4.256±1.376 | -1.479±2.217        | -0.342±0.864 | +0.783±1.397  | +0.017±0.058          | -4.112±2.336 |

## X7 behaviour clusters

|   cluster |   share_search |   share_read |   share_edit |   share_run |   share_test |   n_cmds |   resolved |   size |
|----------:|---------------:|-------------:|-------------:|------------:|-------------:|---------:|-----------:|-------:|
|         0 |          0.348 |        0.34  |        0.157 |       0.049 |        0.009 |   60.331 |      0.297 |    963 |
|         1 |          0.202 |        0.204 |        0.211 |       0.093 |        0.169 |   45.203 |      0.518 |    384 |
|         2 |          0.147 |        0.254 |        0.398 |       0.081 |        0.01  |   56.479 |      0.335 |    952 |
|         3 |          0.164 |        0.197 |        0.197 |       0.324 |        0.025 |   59.95  |      0.403 |    461 |

## X7 cluster shares

|                             |     0 |     1 |     2 |     3 |
|:----------------------------|------:|------:|------:|------:|
| ('by_model', 'qwen38')      | 0.056 | 0.533 | 0.197 | 0.214 |
| ('by_model', 'gemma4_31b')  | 0.448 | 0.007 | 0.44  | 0.105 |
| ('by_model', 'devstral24b') | 0.281 | 0.169 | 0.219 | 0.331 |
| ('by_model', 'gptoss120b')  | 0.529 | 0.031 | 0.44  | 0     |
| ('by_model', 'qwen35_9b')   | 0.21  | 0.252 | 0.288 | 0.25  |
| ('by_model', 'gemma4_12b')  | 0.49  | 0.012 | 0.364 | 0.133 |
| ('by_model', 'ministral8b') | 0.383 | 0.011 | 0.439 | 0.167 |
| ('by_arm', 'A')             | 0.388 | 0.152 | 0.298 | 0.162 |
| ('by_arm', 'B')             | 0.395 | 0.145 | 0.31  | 0.15  |
| ('by_arm', 'C')             | 0.402 | 0.143 | 0.302 | 0.152 |
| ('by_arm', 'L')             | 0.333 | 0.15  | 0.331 | 0.186 |
| ('by_arm', 'O')             | 0.29  | 0.145 | 0.39  | 0.174 |
| ('by_arm', 'OB')            | 0.367 | 0.071 | 0.45  | 0.112 |
| ('by_arm', 'OC')            | 0.274 | 0.138 | 0.379 | 0.21  |

## X8 stability

| arm   |   cells |   agree |   mixed_share |   rate |
|:------|--------:|--------:|--------------:|-------:|
| A     |     210 |   0.81  |         0.19  |  0.314 |
| L     |     210 |   0.862 |         0.138 |  0.35  |
| B     |     210 |   0.838 |         0.162 |  0.367 |
| C     |     210 |   0.857 |         0.143 |  0.338 |
| O     |     210 |   0.814 |         0.186 |  0.374 |
| OC    |     210 |   0.786 |         0.214 |  0.393 |
| OB    |     120 |   0.775 |         0.225 |  0.388 |

## X9 extraction accuracy vs resolution

| scope                      |   episodes |   slope |   spearman |
|:---------------------------|-----------:|--------:|-----------:|
| pooled within model x task |        134 |   0.021 |      0.078 |
| pooled raw (between)       |        163 |   0.338 |      0.208 |
| devstral24b                |         11 |  -0.185 |      0     |
| gemma4_12b                 |         11 |   0.626 |      0.116 |
| gemma4_31b                 |         38 |  -0.113 |     -0.076 |
| gptoss120b                 |          9 |  -0.123 |     -0.052 |
| ministral8b                |         33 |  -0.146 |     -0.166 |
| qwen35_9b                  |          3 |   0     |    nan     |
| qwen38_v2                  |         58 |  -0.384 |     -0.029 |

## X10 verbatim-gold share of resolved patches

| model       |   resolved_patches |   verbatim_share |   median_ratio |   gold_line_recall |
|:------------|-------------------:|-----------------:|---------------:|-------------------:|
| qwen38      |                228 |            0.202 |          0.515 |              0.326 |
| gemma4_31b  |                245 |            0.176 |          0.548 |              0.318 |
| devstral24b |                133 |            0.195 |          0.611 |              0.246 |
| gptoss120b  |                133 |            0.203 |          0.436 |              0.267 |
| qwen35_9b   |                124 |            0.242 |          0.661 |              0.303 |
| gemma4_12b  |                100 |            0.29  |          0.769 |              0.321 |
| ministral8b |                 27 |            0.037 |          0.634 |              0.081 |

## X10 by arm

| arm   |   verbatim |
|:------|-----------:|
| A     |      0.212 |
| B     |      0.188 |
| C     |      0.246 |
| L     |      0.238 |
| O     |      0.178 |
| OB    |      0.172 |
| OC    |      0.188 |

## X11 block length vs effect (delivered cells)

| arm   |   cells |   median_chars |   spearman |     lo |    hi |   d_short |   d_mid |   d_long |
|:------|--------:|---------------:|-----------:|-------:|------:|----------:|--------:|---------:|
| B-L   |     163 |            477 |      0.021 | -0.158 | 0.201 |    -0.018 |  -0.018 |    0     |
| C-L   |     163 |            540 |      0.095 | -0.077 | 0.288 |    -0.054 |  -0.019 |   -0.019 |

## X15 patch size vs gold patch (grid episodes with a patch; churn = added + deleted lines)

| subset          |   patches |   agent_churn_median |   gold_churn_median |   ratio_median |   ratio_le_1 |   ratio_gt_2 |   extra_src_file |
|:----------------|----------:|---------------------:|--------------------:|---------------:|-------------:|-------------:|-----------------:|
| all patches     |       815 |                    6 |                   8 |           1    |        0.666 |        0.161 |            0.066 |
| resolved        |       570 |                    4 |                   4 |           1    |        0.656 |        0.172 |            0.053 |
| unresolved      |       245 |                   21 |                  36 |           0.75 |        0.69  |        0.135 |            0.098 |
| resolved, arm A |       131 |                    4 |                   4 |           1    |        0.687 |        0.153 |            0.046 |
| resolved, arm B |       153 |                    5 |                   5 |           1    |        0.627 |        0.176 |            0.052 |
| resolved, arm C |       140 |                    4 |                   5 |           1    |        0.679 |        0.171 |            0.071 |
| resolved, arm L |       146 |                    5 |                   4 |           1    |        0.637 |        0.185 |            0.041 |

## X12 manipulation check: block items the agent names before any tool output showed them (A, L = control)

| block   | arm   |   cells |   used_any |   items_named |   callers_named |
|:--------|:------|--------:|-----------:|--------------:|----------------:|
| B       | A     |     156 |      0.218 |         0.295 |           0.051 |
| B       | B     |     156 |      0.244 |         0.494 |           0.199 |
| B       | C     |     156 |      0.301 |         0.667 |           0.314 |
| B       | L     |     156 |      0.179 |         0.199 |           0.038 |
| C       | A     |     159 |      0.283 |         0.384 |           0.069 |
| C       | B     |     159 |      0.264 |         0.509 |           0.189 |
| C       | C     |     159 |      0.327 |         0.723 |           0.314 |
| C       | L     |     159 |      0.201 |         0.252 |           0.031 |

X12 within model x task, use vs resolved: r = 0.011 (n 315); resolve rate used 0.522 vs not 0.524

## X13 Part 1 items

519 CoRe items x 7 models: all right 0.426, all wrong 0.013, mean pairwise kappa 0.357; variance share item 0.410, model 0.051, residual 0.539

## X13 Part 1 errors

|    | model       | prop     |   accuracy |   miss |   invent |
|---:|:------------|:---------|-----------:|-------:|---------:|
|  0 | qwen38      | control  |      0.927 |  0.138 |    0     |
|  1 | qwen38      | data     |      0.908 |  0.091 |    0.093 |
|  2 | qwen38      | infoflow |      0.759 |  0.368 |    0.031 |
|  3 | gemma4_31b  | control  |      0.945 |  0.08  |    0.026 |
|  4 | gemma4_31b  | data     |      0.924 |  0.052 |    0.093 |
|  5 | gemma4_31b  | infoflow |      0.8   |  0.274 |    0.078 |
|  6 | devstral24b | control  |      0.764 |  0.287 |    0.179 |
|  7 | devstral24b | data     |      0.772 |  0.26  |    0.206 |
|  8 | devstral24b | infoflow |      0.665 |  0.509 |    0.031 |
|  9 | gptoss120b  | control  |      0.885 |  0.195 |    0.026 |
| 10 | gptoss120b  | data     |      0.891 |  0.104 |    0.112 |
| 11 | gptoss120b  | infoflow |      0.847 |  0.226 |    0.031 |
| 12 | qwen35_9b   | control  |      0.879 |  0.161 |    0.077 |
| 13 | qwen35_9b   | data     |      0.848 |  0.169 |    0.121 |
| 14 | qwen35_9b   | infoflow |      0.671 |  0.425 |    0.062 |
| 15 | gemma4_12b  | control  |      0.927 |  0.08  |    0.051 |
| 16 | gemma4_12b  | data     |      0.87  |  0.039 |    0.196 |
| 17 | gemma4_12b  | infoflow |      0.859 |  0.16  |    0.109 |
| 18 | ministral8b | control  |      0.673 |  0.368 |    0.282 |
| 19 | ministral8b | data     |      0.609 |  0.104 |    0.589 |
| 20 | ministral8b | infoflow |      0.635 |  0.245 |    0.516 |

## X13 Part 1 reasoning

|    | model      |   right |   wrong |   ratio_wrong_vs_right |
|---:|:-----------|--------:|--------:|-----------------------:|
|  0 | qwen38     |  -0.095 |   0.608 |                  2.018 |
|  1 | gemma4_31b |  -0.063 |   0.507 |                  1.767 |
|  2 | gptoss120b |  -0.034 |   0.238 |                  1.312 |
|  3 | qwen35_9b  |  -0.045 |   0.179 |                  1.25  |
|  4 | gemma4_12b |  -0.046 |   0.352 |                  1.489 |

## X13 Part 1 retest

|    | comparison                        |   items |   acc_1 |   acc_2 |   item_agreement |
|---:|:----------------------------------|--------:|--------:|--------:|-----------------:|
|  0 | qwen38 (first run)                |     519 |   0.865 |   0.881 |            0.95  |
|  1 | qwen35_9b (vLLM default sampling) |     519 |   0.8   |   0.823 |            0.911 |

## X13 Part 1 by_prop

|             |   control |   data |   infoflow |
|:------------|----------:|-------:|-----------:|
| qwen38      |     0.927 |  0.908 |      0.759 |
| gemma4_31b  |     0.945 |  0.924 |      0.8   |
| devstral24b |     0.764 |  0.772 |      0.665 |
| gptoss120b  |     0.885 |  0.891 |      0.847 |
| qwen35_9b   |     0.879 |  0.848 |      0.671 |
| gemma4_12b  |     0.927 |  0.87  |      0.859 |
| ministral8b |     0.673 |  0.609 |      0.635 |

## X14 outcome classes by model

| model       |   resolved |   no patch |   wrong file |   right file, wrong function |   right function, wrong fix |
|:------------|-----------:|-----------:|-------------:|-----------------------------:|----------------------------:|
| qwen38      |      0.633 |      0.075 |        0.004 |                        0.033 |                       0.254 |
| gemma4_31b  |      0.567 |      0.125 |        0.008 |                        0.062 |                       0.238 |
| devstral24b |      0.358 |      0.558 |        0     |                        0.017 |                       0.067 |
| gptoss120b  |      0.279 |      0.567 |        0.021 |                        0.017 |                       0.117 |
| qwen35_9b   |      0.296 |      0.638 |        0.008 |                        0.021 |                       0.038 |
| gemma4_12b  |      0.208 |      0.746 |        0.017 |                        0.004 |                       0.025 |
| ministral8b |      0.054 |      0.921 |        0     |                        0.004 |                       0.021 |

## X14 outcome classes by arm (no patch from step/context limit: 0.969)

|                       |   resolved |   no patch |   wrong file |   right file, wrong function |   right function, wrong fix |
|:----------------------|-----------:|-----------:|-------------:|-----------------------------:|----------------------------:|
| ('no reasoning', 'A') |      0.242 |      0.683 |        0     |                        0.008 |                       0.067 |
| ('no reasoning', 'B') |      0.183 |      0.783 |        0     |                        0.008 |                       0.025 |
| ('no reasoning', 'C') |      0.2   |      0.75  |        0     |                        0     |                       0.05  |
| ('no reasoning', 'L') |      0.2   |      0.742 |        0     |                        0.025 |                       0.033 |
| ('reasoning', 'A')    |      0.343 |      0.46  |        0.023 |                        0.023 |                       0.15  |
| ('reasoning', 'B')    |      0.44  |      0.393 |        0.007 |                        0.04  |                       0.12  |
| ('reasoning', 'C')    |      0.393 |      0.45  |        0.013 |                        0.017 |                       0.127 |
| ('reasoning', 'L')    |      0.41  |      0.417 |        0.003 |                        0.03  |                       0.14  |

## manipulation check: share of given functions mentioned in the fix phase

| model       |     B |     C |     L |
|:------------|------:|------:|------:|
| qwen38      | 0.666 | 0.644 | 0.705 |
| gemma4_31b  | 0.913 | 0.913 | 0.913 |
| devstral24b | 0.758 | 0.758 | 0.735 |
| gptoss120b  | 0.944 | 0.917 | 0.917 |
| qwen35_9b   | 0.833 | 0.833 | 0.833 |
| gemma4_12b  | 0.955 | 0.955 | 0.955 |
| ministral8b | 0.866 | 0.866 | 0.836 |
