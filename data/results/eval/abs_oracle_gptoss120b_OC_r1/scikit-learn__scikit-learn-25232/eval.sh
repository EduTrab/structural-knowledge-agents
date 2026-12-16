#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff f7eea978097085a6781a0e92fc14ba7712a52d75
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -v --no-use-pep517 --no-build-isolation -e .
git checkout f7eea978097085a6781a0e92fc14ba7712a52d75 sklearn/impute/tests/test_iterative_imputer_fill_value.py
git apply -v - <<'EOF_114329324912'
diff --git a/sklearn/impute/tests/test_iterative_imputer_fill_value.py b/sklearn/impute/tests/test_iterative_imputer_fill_value.py
new file mode 100644
index 000000000..2fec96fd4
--- /dev/null
+++ b/sklearn/impute/tests/test_iterative_imputer_fill_value.py
@@ -0,0 +1,157 @@
+import numpy as np
+from numpy.testing import assert_array_equal, assert_allclose
+
+from sklearn.experimental import enable_iterative_imputer  # noqa: F401
+from sklearn.impute import IterativeImputer, SimpleImputer
+
+
+def test_iterative_imputer_constant_fill_value_propagation():
+    """Check that IterativeImputer propagates fill_value to the internal SimpleImputer."""
+    X = np.array([[-1, 2, 3, -1], [4, -1, 5, -1], [6, 7, -1, -1], [8, 9, 0, -1]], dtype=float)
+
+    fill_value = 100
+    imputer = IterativeImputer(
+        missing_values=-1,
+        initial_strategy="constant",
+        fill_value=fill_value,
+        max_iter=0,
+    )
+    imputer.fit_transform(X)
+    # statistics_ for SimpleImputer with strategy="constant" is the fill value per feature
+    assert_array_equal(imputer.initial_imputer_.statistics_, np.full(X.shape[1], fill_value))
+
+
+def test_iterative_imputer_constant_fill_value_default_none_numeric_zero():
+    """When fill_value=None and strategy='constant', 0 is used for numeric data."""
+    X = np.array([[np.nan, 1.0], [2.0, np.nan], [3.0, 4.0]], dtype=float)
+
+    imputer = IterativeImputer(
+        initial_strategy="constant",
+        fill_value=None,
+        max_iter=0,
+    )
+    Xt = imputer.fit_transform(X)
+
+    # statistics_ should be zeros for all features (numeric default)
+    assert_array_equal(imputer.initial_imputer_.statistics_, np.zeros(X.shape[1]))
+
+    # output should have NaNs replaced by 0
+    expected = np.array([[0.0, 1.0], [2.0, 0.0], [3.0, 4.0]], dtype=float)
+    assert_allclose(Xt, expected, atol=0, rtol=0)
+
+
+def test_iterative_imputer_constant_fill_nan_with_numeric_missing():
+    """Allow np.nan as fill_value when missing_values is not np.nan."""
+    X = np.array([[1.0, -1.0], [2.0, 3.0], [-1.0, 5.0]], dtype=float)
+
+    imputer = IterativeImputer(
+        missing_values=-1.0,
+        initial_strategy="constant",
+        fill_value=np.nan,
+        max_iter=0,
+    )
+    Xt = imputer.fit_transform(X)
+
+    # Positions with missing_values (-1) should become np.nan
+    mask_missing = X == -1.0
+    assert np.isnan(Xt[mask_missing]).all()
+    # Non-missing positions should remain unchanged
+    assert_allclose(Xt[~mask_missing], X[~mask_missing], atol=0, rtol=0)
+
+    # The internal SimpleImputer's statistics_ should be NaN for constant np.nan
+    assert np.isnan(imputer.initial_imputer_.statistics_).all()
+
+
+def test_iterative_imputer_constant_fill_value_keep_empty_features():
+    """With keep_empty_features=True, all-missing columns are kept and filled with fill_value."""
+    X = np.array(
+        [
+            [1.0, np.nan, np.nan],
+            [2.0, np.nan, np.nan],
+            [3.0, 4.0, np.nan],
+        ],
+        dtype=float,
+    )
+    # Column 2 is entirely missing; column 1 is partially missing.
+    fill_value = 7.0
+    imputer = IterativeImputer(
+        initial_strategy="constant",
+        fill_value=fill_value,
+        keep_empty_features=True,
+        max_iter=0,
+    )
+    Xt = imputer.fit_transform(X)
+
+    # Shape should be preserved (no dropping of empty columns)
+    assert Xt.shape == X.shape
+
+    # All NaNs should be replaced by the constant fill_value
+    expected = np.array(
+        [
+            [1.0, fill_value, fill_value],
+            [2.0, fill_value, fill_value],
+            [3.0, 4.0,        fill_value],
+        ],
+        dtype=float,
+    )
+    assert_allclose(Xt, expected, atol=0, rtol=0)
+
+
+def test_iterative_imputer_fill_value_ignored_when_strategy_not_constant():
+    """If initial_strategy is not 'constant', fill_value should have no effect."""
+    X = np.array(
+        [
+            [1.0, np.nan, 3.0],
+            [4.0, 5.0,    np.nan],
+            [7.0, 8.0,    9.0],
+        ],
+        dtype=float,
+    )
+    # Choose a fill_value that would clearly change results if used
+    fill_value = 999.0
+
+    it_imputer = IterativeImputer(
+        initial_strategy="mean",
+        fill_value=fill_value,
+        max_iter=0,
+    )
+    si_imputer = SimpleImputer(strategy="mean")
+
+    Xt_iterative = it_imputer.fit_transform(X)
+    Xt_simple = si_imputer.fit_transform(X)
+
+    # Results should match SimpleImputer(strategy='mean'), ignoring fill_value
+    assert_allclose(Xt_iterative, Xt_simple, rtol=1e-12, atol=0)
+
+def test_iterative_imputer_constant_fill_value_propagation_with_iterations():
+    """Check that fill_value is propagated even when max_iter > 0."""
+    import numpy as np
+    from numpy.testing import assert_array_equal, assert_allclose
+    from sklearn.experimental import enable_iterative_imputer  # noqa: F401
+    from sklearn.impute import IterativeImputer
+
+    # Ensure no column is entirely missing to avoid zero-sample training issues
+    X = np.array(
+        [
+            [-1.0,  2.0,  3.0,  4.0],
+            [ 5.0, -1.0,  6.0,  7.0],
+            [ 8.0,  9.0, -1.0, 10.0],
+            [11.0, 12.0, 13.0, -1.0],
+        ],
+        dtype=float,
+    )
+    fill_value = 123.0
+    imputer = IterativeImputer(
+        missing_values=-1.0,
+        initial_strategy="constant",
+        fill_value=fill_value,
+        max_iter=1,
+    )
+    imputer.fit_transform(X)
+    # Ensure the internal SimpleImputer was configured with the provided fill_value
+    assert_array_equal(imputer.initial_imputer_.statistics_, np.full(X.shape[1], fill_value))
+
+    # The initial SimpleImputer should fill the missing positions with the constant fill_value
+    Xt0 = imputer.initial_imputer_.transform(X)
+    mask = (X == -1.0)
+    assert_allclose(Xt0[mask], np.full(mask.sum(), fill_value), atol=0, rtol=0)

EOF_114329324912
: '>>>>> Start Test Output'
pytest -rA sklearn/impute/tests/test_iterative_imputer_fill_value.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout f7eea978097085a6781a0e92fc14ba7712a52d75 sklearn/impute/tests/test_iterative_imputer_fill_value.py
