#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff 9f0b959a8c9195d1b6e203f08b698e052b426ca9
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -v --no-use-pep517 --no-build-isolation -e .
git checkout 9f0b959a8c9195d1b6e203f08b698e052b426ca9 sklearn/model_selection/tests/test_stratifiedkfold_shuffle_extended.py
git apply -v - <<'EOF_114329324912'
diff --git a/sklearn/model_selection/tests/test_stratifiedkfold_shuffle_extended.py b/sklearn/model_selection/tests/test_stratifiedkfold_shuffle_extended.py
new file mode 100644
index 000000000..66bb46c44
--- /dev/null
+++ b/sklearn/model_selection/tests/test_stratifiedkfold_shuffle_extended.py
@@ -0,0 +1,184 @@
+import numpy as np
+import pytest
+
+from sklearn.model_selection import StratifiedKFold
+from sklearn.utils.multiclass import type_of_target
+
+
+def collect_test_sets(kf, X, y):
+    # Return sorted list of tuples of test indices for deterministic comparison
+    return sorted([tuple(test_idx) for _, test_idx in kf.split(X, y)])
+
+
+def test_shuffle_stratifiedkfold_binary_different_seeds_change_test_sets():
+    # Reproduce issue: ensure per-class shuffling leads to different splits across random_state
+    X = np.arange(10)
+    y = [0] * 5 + [1] * 5
+
+    kf1 = StratifiedKFold(n_splits=5, shuffle=True, random_state=0)
+    kf2 = StratifiedKFold(n_splits=5, shuffle=True, random_state=1)
+
+    test_set1 = collect_test_sets(kf1, X, y)
+    test_set2 = collect_test_sets(kf2, X, y)
+    assert test_set1 != test_set2, "Different seeds should produce different test sets, not merely different order"
+
+
+def test_shuffle_stratifiedkfold_multiclass_different_seeds_change_test_sets():
+    # Multiclass case: 3 classes, equal sizes
+    X = np.arange(15)
+    y = [0] * 5 + [1] * 5 + [2] * 5
+
+    kf1 = StratifiedKFold(n_splits=5, shuffle=True, random_state=42)
+    kf2 = StratifiedKFold(n_splits=5, shuffle=True, random_state=123)
+
+    test_set1 = collect_test_sets(kf1, X, y)
+    test_set2 = collect_test_sets(kf2, X, y)
+    assert test_set1 != test_set2, "Different seeds should produce different test sets for multiclass as well"
+
+
+def test_shuffle_stratifiedkfold_determinism_same_seed_same_splits():
+    # Determinism: same random_state should yield identical splits when re-instantiated
+    X = np.arange(20)
+    y = [0] * 10 + [1] * 10
+
+    kf1 = StratifiedKFold(n_splits=10, shuffle=True, random_state=7)
+    kf2 = StratifiedKFold(n_splits=10, shuffle=True, random_state=7)
+
+    ts1 = collect_test_sets(kf1, X, y)
+    ts2 = collect_test_sets(kf2, X, y)
+    assert ts1 == ts2, "Same seed must produce identical test sets"
+
+
+def test_shuffle_stratifiedkfold_same_instance_same_splits_across_calls():
+    # Same instance should yield the same splits on multiple calls
+    X = np.arange(30)
+    y = [0] * 10 + [1] * 10 + [2] * 10
+
+    kf = StratifiedKFold(n_splits=10, shuffle=True, random_state=0)
+
+    ts1 = collect_test_sets(kf, X, y)
+    # Call split again; should be identical for fixed seeded RNG within class shuffling
+    ts2 = collect_test_sets(kf, X, y)
+    assert ts1 == ts2, "Same instance with fixed seed must produce identical splits across calls"
+
+
+def test_shuffle_stratifiedkfold_none_seed_gives_variation_across_calls():
+    # When random_state=None and shuffle=True, multiple calls should often produce different splits
+    X = np.arange(20)
+    y = [0] * 10 + [1] * 10
+
+    kf = StratifiedKFold(n_splits=5, shuffle=True, random_state=None)
+    ts1 = collect_test_sets(kf, X, y)
+    ts2 = collect_test_sets(kf, X, y)
+    ts3 = collect_test_sets(kf, X, y)
+    # Expect at least some variation without a fixed seed; check across multiple calls to reduce flakiness
+    unique = {tuple(ts) for ts in [ts1, ts2, ts3]}
+    assert len(unique) > 1, "Without a fixed seed, splits should vary across calls"
+
+def test_shuffle_stratifiedkfold_unbalanced_classes_different_seeds():
+    # Unbalanced classes and n_splits not dividing class counts evenly
+    # Class 0: 7 samples, Class 1: 13 samples, total 20, using 6 splits
+    X = np.arange(20)
+    y = np.array([0] * 7 + [1] * 13)
+
+    assert type_of_target(y) == "binary"
+
+    kf1 = StratifiedKFold(n_splits=6, shuffle=True, random_state=3)
+    kf2 = StratifiedKFold(n_splits=6, shuffle=True, random_state=99)
+
+    ts1 = collect_test_sets(kf1, X, y)
+    ts2 = collect_test_sets(kf2, X, y)
+
+    assert ts1 != ts2, "Different seeds must produce different test sets even for unbalanced classes"
+
+    # Additionally, check that each fold's test set preserves stratification as evenly as possible
+    # Count class labels in each test fold
+    def per_fold_counts(kf):
+        counts = []
+        for _, test_idx in kf.split(X, y):
+            labels = y[test_idx]
+            counts.append((np.sum(labels == 0), np.sum(labels == 1)))
+        return counts
+
+    counts1 = per_fold_counts(StratifiedKFold(n_splits=6, shuffle=True, random_state=3))
+    # The distribution should be close to proportional: total (7,13) over 6 folds
+    # Expected per fold sizes are either (1,2) or (1,3) occasionally, depending on rounding.
+    # We do not assert exact counts but that no fold is missing a class unless unavoidable.
+    for c0, c1 in counts1:
+        assert c0 >= 0 and c1 >= 0
+        # In StratifiedKFold, each fold should receive samples from both classes where possible.
+        # With 7 samples of class 0 across 6 folds, it's possible that exactly one fold gets 2 and others get 1.
+        # Ensure that we don't end up with folds missing class entirely without necessity.
+        assert not (c0 == 0 and c1 > 0), "A fold should include minority class samples when available"
+
+
+def test_shuffle_false_produces_consistent_splits_irrespective_of_seed():
+    # For shuffle=False, random_state should have no effect; splits are deterministic and consistent
+    X = np.arange(12)
+    y = [0] * 6 + [1] * 6
+
+    kf_no_shuffle_1 = StratifiedKFold(n_splits=6, shuffle=False, random_state=0)
+    kf_no_shuffle_2 = StratifiedKFold(n_splits=6, shuffle=False, random_state=999)
+
+    ts1 = collect_test_sets(kf_no_shuffle_1, X, y)
+    ts2 = collect_test_sets(kf_no_shuffle_2, X, y)
+
+    assert ts1 == ts2, "When shuffle=False, random_state should not affect splits"
+
+
+def test_shuffle_true_changes_content_not_just_order():
+    # Ensure that shuffle=True with different seeds changes actual content of test folds,
+    # not only the order of folds.
+    X = np.arange(20)
+    # Two classes with contiguous blocks to make the previous bug more apparent
+    y = np.array([1] * 10 + [0] * 10)
+
+    kf_a = StratifiedKFold(n_splits=10, shuffle=True, random_state=10)
+    kf_b = StratifiedKFold(n_splits=10, shuffle=True, random_state=11)
+
+    # Get unsorted list to detect both content and order differences
+    folds_a = [tuple(test_idx) for _, test_idx in kf_a.split(X, y)]
+    folds_b = [tuple(test_idx) for _, test_idx in kf_b.split(X, y)]
+
+    # Compare sets to detect content differences across folds
+    assert set(folds_a) != set(folds_b), "Different seeds should change the actual composition of test folds"
+
+
+ 
+
+def test_shuffle_randomstate_int_vs_instance_produce_same_splits():
+    X = np.arange(30)
+    y = [0] * 10 + [1] * 10 + [2] * 10
+    seed = 17
+    kf_int = StratifiedKFold(n_splits=10, shuffle=True, random_state=seed)
+    kf_rs = StratifiedKFold(n_splits=10, shuffle=True, random_state=np.random.RandomState(seed))
+    ts_int = collect_test_sets(kf_int, X, y)
+    ts_rs = collect_test_sets(kf_rs, X, y)
+    assert ts_int == ts_rs, "Int seed and RandomState instance with same seed must produce identical splits"
+def test_randomstate_instance_consumption_is_not_single_randint():
+    # Ensure StratifiedKFold uses the provided RandomState directly for shuffling,
+    # not by deriving a new RNG from a single randint draw.
+    # This detects the mutant that consumes one randint and reseeds a new RNG.
+    X = np.arange(10)
+    y = [0] * 5 + [1] * 5
+    seed = 123
+
+    rs = np.random.RandomState(seed)
+    kf = StratifiedKFold(n_splits=5, shuffle=True, random_state=rs)
+    # Force consumption within _make_test_folds
+    _ = list(kf.split(X, y))
+    state_after_split = rs.get_state()
+
+    # Compare to a RandomState advanced by exactly one randint
+    rs_one = np.random.RandomState(seed)
+    rs_one.randint(0, 2147483647)
+    state_after_one_randint = rs_one.get_state()
+
+    assert not _rs_states_equal(state_after_split, state_after_one_randint), (
+        "StratifiedKFold should use the provided RandomState directly for shuffling; "
+        "its state after splitting must not be identical to the state after a single randint draw."
+    )
+
+
+def _rs_states_equal(s1, s2):
+    return (s1[0] == s2[0] and np.array_equal(s1[1], s2[1]) and s1[2:] == s2[2:])

EOF_114329324912
: '>>>>> Start Test Output'
pytest -rA sklearn/model_selection/tests/test_stratifiedkfold_shuffle_extended.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 9f0b959a8c9195d1b6e203f08b698e052b426ca9 sklearn/model_selection/tests/test_stratifiedkfold_shuffle_extended.py
