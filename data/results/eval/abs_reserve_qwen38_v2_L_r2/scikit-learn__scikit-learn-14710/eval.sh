#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff 4b6273b87442a4437d8b3873ea3022ae163f4fdf
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -v --no-use-pep517 --no-build-isolation -e .
git checkout 4b6273b87442a4437d8b3873ea3022ae163f4fdf sklearn/ensemble/_hist_gradient_boosting/tests/test_string_target_early_stopping.py
git apply -v - <<'EOF_114329324912'
diff --git a/sklearn/ensemble/_hist_gradient_boosting/tests/test_string_target_early_stopping.py b/sklearn/ensemble/_hist_gradient_boosting/tests/test_string_target_early_stopping.py
new file mode 100644
index 000000000..073a4f83d
--- /dev/null
+++ b/sklearn/ensemble/_hist_gradient_boosting/tests/test_string_target_early_stopping.py
@@ -0,0 +1,131 @@
+
+import numpy as np
+import pytest
+
+# Explicitly enable experimental feature
+from sklearn.experimental import enable_hist_gradient_boosting  # noqa: F401
+from sklearn.ensemble import HistGradientBoostingClassifier
+from sklearn.metrics import accuracy_score
+
+
+@pytest.mark.parametrize("scoring", [None, "loss"])
+@pytest.mark.parametrize("validation_fraction", [0.1, None])
+def test_string_target_early_stopping_binary(scoring, validation_fraction):
+    # Regression test and coverage for early stopping with string targets
+    # Ensure that both with validation data and without validation data work
+    rng = np.random.RandomState(0)
+    X = rng.randn(120, 8)
+    # Create somewhat imbalanced but valid binary string labels
+    y = np.array(['cat'] * 60 + ['dog'] * 60, dtype=object)
+    rng.shuffle(y)
+
+    clf = HistGradientBoostingClassifier(
+        n_iter_no_change=5,
+        max_iter=20,
+        validation_fraction=validation_fraction,
+        scoring=scoring,
+        random_state=0
+    )
+    clf.fit(X, y)
+
+    # Basic sanity checks
+    y_pred = clf.predict(X)
+    assert set(np.unique(y_pred)).issubset(set(np.unique(y)))
+    # When validation_fraction is None, validation scores may be empty
+    assert hasattr(clf, "train_score_")
+    assert clf.train_score_.shape[0] >= 1
+    assert hasattr(clf, "validation_score_")
+    if validation_fraction is None:
+        assert clf.validation_score_.shape[0] == 0
+    else:
+        assert clf.validation_score_.shape[0] >= 1
+
+
+@pytest.mark.parametrize("scoring", [None, "accuracy"])
+@pytest.mark.parametrize("validation_fraction", [0.2, None])
+def test_string_target_early_stopping_multiclass(scoring, validation_fraction):
+    # Multiclass string targets including unicode strings
+    rng = np.random.RandomState(42)
+    X = rng.randn(150, 5)
+    classes = np.array(['α', 'beta', 'gamma'], dtype=object)  # mix unicode and ascii
+    y = np.repeat(classes, 50)
+    rng.shuffle(y)
+
+    clf = HistGradientBoostingClassifier(
+        n_iter_no_change=5,
+        max_iter=30,
+        validation_fraction=validation_fraction,
+        scoring=scoring,
+        random_state=42
+    )
+    clf.fit(X, y)
+    y_pred = clf.predict(X)
+    assert set(np.unique(y_pred)).issubset(set(np.unique(y)))
+
+
+@pytest.mark.parametrize("validation_fraction", [0.15, None])
+def test_callable_scorer_string_target(validation_fraction):
+    # Custom callable scorer that uses estimator predictions against provided y.
+    # This used to fail because y_true were encoded ints while y_pred were strings.
+    rng = np.random.RandomState(123)
+    X = rng.randn(200, 6)
+    y = np.array(['x'] * 100 + ['y'] * 100, dtype=object)
+    rng.shuffle(y)
+
+    def my_scorer(est, Xb, yb):
+        return accuracy_score(yb, est.predict(Xb))
+
+    clf = HistGradientBoostingClassifier(
+        n_iter_no_change=4,
+        max_iter=15,
+        validation_fraction=validation_fraction,
+        scoring=my_scorer,
+        random_state=123
+    )
+    clf.fit(X, y)
+    # Ensure training proceeded and predictions are valid
+    assert clf.train_score_.shape[0] >= 1
+    y_pred = clf.predict(X)
+    assert set(np.unique(y_pred)).issubset(set(np.unique(y)))
+
+
+def test_warm_start_with_string_target_and_default_scoring():
+    # Ensure warm_start path also works with string targets and scorer-based early stopping
+    rng = np.random.RandomState(7)
+    X = rng.randn(180, 7)
+    y = np.array(['red'] * 90 + ['blue'] * 90, dtype=object)
+    rng.shuffle(y)
+
+    clf = HistGradientBoostingClassifier(
+        n_iter_no_change=3,
+        max_iter=5,
+        warm_start=True,
+        random_state=7
+    )
+    clf.fit(X, y)
+    # Increase max_iter and fit again
+    clf.set_params(max_iter=10)
+    clf.fit(X, y)
+
+    y_pred = clf.predict(X)
+    assert set(np.unique(y_pred)).issubset(set(np.unique(y)))
+    assert clf.train_score_.shape[0] >= 1
+
+
+def test_integer_validation_fraction_with_string_target():
+    # validation_fraction can be an absolute integer size
+    rng = np.random.RandomState(21)
+    X = rng.randn(105, 4)
+    y = np.array(['a'] * 35 + ['b'] * 35 + ['c'] * 35, dtype=object)
+    rng.shuffle(y)
+
+    clf = HistGradientBoostingClassifier(
+        n_iter_no_change=4,
+        max_iter=12,
+        validation_fraction=10,  # absolute number of validation samples
+        random_state=21
+    )
+    clf.fit(X, y)
+    y_pred = clf.predict(X)
+    assert set(np.unique(y_pred)).issubset(set(np.unique(y)))
+    assert clf.validation_score_.shape[0] >= 1

EOF_114329324912
: '>>>>> Start Test Output'
pytest -rA sklearn/ensemble/_hist_gradient_boosting/tests/test_string_target_early_stopping.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 4b6273b87442a4437d8b3873ea3022ae163f4fdf sklearn/ensemble/_hist_gradient_boosting/tests/test_string_target_early_stopping.py
