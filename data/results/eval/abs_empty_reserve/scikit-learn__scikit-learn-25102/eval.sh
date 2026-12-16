#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff f9a1cf072da9d7375d6c2163f68a6038b13b310f
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -v --no-use-pep517 --no-build-isolation -e .
git checkout f9a1cf072da9d7375d6c2163f68a6038b13b310f sklearn/feature_selection/tests/test_dataframe_output_preserve_dtypes.py
git apply -v - <<'EOF_114329324912'
diff --git a/sklearn/feature_selection/tests/test_dataframe_output_preserve_dtypes.py b/sklearn/feature_selection/tests/test_dataframe_output_preserve_dtypes.py
new file mode 100644
index 000000000..3fa47b0ae
--- /dev/null
+++ b/sklearn/feature_selection/tests/test_dataframe_output_preserve_dtypes.py
@@ -0,0 +1,176 @@
+import numpy as np
+import pytest
+from numpy.testing import assert_array_equal
+from sklearn.base import BaseEstimator
+
+from sklearn.feature_selection._base import SelectorMixin
+from sklearn.feature_selection import SelectKBest, chi2
+from sklearn.datasets import load_iris
+
+
+class StepSelector(SelectorMixin, BaseEstimator):
+    """Retain every `step` features (beginning with 0).
+
+    If `step < 1`, then no features are selected.
+    """
+
+    def __init__(self, step=2):
+        self.step = step
+
+    def fit(self, X, y=None):
+        # Use the new cast_to_ndarray=False path to avoid coercing pandas dtypes
+        X = self._validate_data(X)
+        return self
+
+    def _get_support_mask(self):
+        mask = np.zeros(self.n_features_in_, dtype=bool)
+        if self.step >= 1:
+            mask[:: self.step] = True
+        return mask
+
+
+@pytest.mark.filterwarnings("ignore:No features were selected:UserWarning")
+def test_stepselector_dataframe_preserves_dtypes_and_index_and_empty_selection():
+    """Check that a custom selector preserves pandas dtypes and index and handles empty selection."""
+    pd = pytest.importorskip("pandas")
+
+    X = pd.DataFrame(
+        {
+            "a_f16": pd.Series([1.0, 2.4, 4.5], dtype=np.float16),
+            "b_f32": pd.Series([5.0, 6.1, 7.2], dtype=np.float32),
+            "c_f64": pd.Series([3.0, 2.4, 1.2], dtype=np.float64),
+            "d_cat": pd.Series(["x", "y", "x"], dtype="category"),
+            "e_cat_ord": pd.Series(
+                pd.Categorical(["low", "med", "low"], ordered=True, categories=["low", "med", "high"])
+            ),
+            "f_dt": pd.to_datetime(["2020-01-01", "2020-01-02", "2020-01-03"]),
+            "g_td": pd.to_timedelta([1, 2, 3], unit="D"),
+        }
+    )
+    # Use an arbitrary index to ensure it's preserved
+    X.index = pd.Index([10, 20, 30], name="custom_index")
+
+    # Test with different steps to select different subsets
+    for step in [1, 2, 3]:
+        sel = StepSelector(step=step).set_output(transform="pandas")
+        sel.fit(X)
+        X_out = sel.transform(X)
+
+        # Columns should be every `step` columns starting at 0
+        expected_cols = X.columns[::step]
+        assert set(X_out.columns) == set(expected_cols)
+        # Dtypes should be preserved exactly
+        for name, dtype in X_out.dtypes.items():
+            assert dtype == X.dtypes[name], f"dtype mismatch for column {name}: {dtype} != {X.dtypes[name]}"
+        # Index should be preserved
+        assert_array_equal(X_out.index, X.index)
+
+    # Empty selection when step < 1
+    sel0 = StepSelector(step=0).set_output(transform="pandas")
+    sel0.fit(X)
+    with pytest.warns(UserWarning):
+        X_empty = sel0.transform(X)
+    # Shape and index preserved
+    assert X_empty.shape == (X.shape[0], 0)
+    assert_array_equal(X_empty.index, X.index)
+
+
+def test_selectkbest_dataframe_preserves_dtypes_general():
+    """Non-regression: SelectKBest should preserve pandas dtypes for selected columns.
+
+    This mirrors the original issue where categorical and float16 were coerced to float64.
+    """
+    pd = pytest.importorskip("pandas")
+
+    X, y = load_iris(return_X_y=True, as_frame=True)
+    # Ensure at least one non-default float dtype and a categorical column are present
+    X = X.astype(
+        {
+            "petal length (cm)": np.float16,
+            "petal width (cm)": np.float32,
+        }
+    )
+    # Add a categorical column derived from y (ordinal-like)
+    X["target_cat"] = y.astype("category")
+
+    # Configure pandas output
+    sel = SelectKBest(chi2, k=3).set_output(transform="pandas")
+    X_out = sel.fit_transform(X, y)
+
+    # The transform should return a pandas DataFrame
+    assert hasattr(X_out, "dtypes"), "Output is not a pandas DataFrame"
+
+    # The selected columns' dtypes should match the input DataFrame's dtypes
+    for name, dtype in X_out.dtypes.items():
+        assert dtype == X.dtypes[name], f"dtype mismatch for column {name}: {dtype} != {X.dtypes[name]}"
+
+    # Index should be preserved
+    assert_array_equal(X_out.index, X.index)
+
+
+def test_selectkbest_empty_selection_returns_empty_dataframe_and_preserves_index():
+    """Selecting zero features returns empty DataFrame with preserved index."""
+    pd = pytest.importorskip("pandas")
+
+    X, y = load_iris(return_X_y=True, as_frame=True)
+    X.index = pd.Index(range(100, 100 + len(X)))
+
+    sel = SelectKBest(chi2, k=0).set_output(transform="pandas")
+    with pytest.warns(UserWarning):
+        X_out = sel.fit_transform(X, y)
+
+    assert X_out.shape == (X.shape[0], 0)
+    assert_array_equal(X_out.index, X.index)
+
+def test_numpy_empty_selection_returns_empty_array_and_preserves_shape_and_dtype():
+    sel = StepSelector(step=0)  # no set_output -> numpy output
+    X = np.arange(12, dtype=np.float32).reshape(3, 4)
+    sel.fit(X)
+    with pytest.warns(UserWarning):
+        X_out = sel.transform(X)
+    assert isinstance(X_out, np.ndarray)
+    assert X_out.shape == (X.shape[0], 0)
+    # dtype of the empty array should match input dtype
+    assert X_out.dtype == X.dtype
+
+def test_default_output_is_numpy_for_dataframe_input_selectkbest_and_stepselector():
+    """Without set_output(transform="pandas"), transformers must return numpy arrays
+    even when the input is a pandas DataFrame."""
+    pd = pytest.importorskip("pandas")
+    X = pd.DataFrame(
+        {
+            "a_f16": pd.Series([1.0, 2.0, 3.0], dtype=np.float16),
+            "b_f32": pd.Series([4.0, 5.0, 6.0], dtype=np.float32),
+            "c_f64": pd.Series([7.0, 8.0, 9.0], dtype=np.float64),
+        }
+    )
+    y = pd.Series([0, 1, 0])
+
+    # SelectKBest with default output should yield a numpy.ndarray
+    sel_kbest = SelectKBest(chi2, k=2)
+    X_out_kbest = sel_kbest.fit_transform(X, y)
+    assert isinstance(X_out_kbest, np.ndarray), "Default output must be numpy.ndarray, not pandas DataFrame"
+
+    # StepSelector with default output should yield a numpy.ndarray
+    sel_step = StepSelector(step=2)
+    X_out_step = sel_step.fit_transform(X)
+    assert isinstance(X_out_step, np.ndarray), "Default output must be numpy.ndarray, not pandas DataFrame"
+
+def test_default_output_empty_selection_numpy_for_dataframe_input():
+    """Empty selection with default output must return a numpy ndarray of shape (n_samples, 0)
+    even when the input is a pandas DataFrame."""
+    pd = pytest.importorskip("pandas")
+    X = pd.DataFrame(
+        {
+            "a_f16": pd.Series([1.0, 2.0, 3.0], dtype=np.float16),
+            "b_f32": pd.Series([4.0, 5.0, 6.0], dtype=np.float32),
+        }
+    )
+    y = pd.Series([0, 1, 0])
+
+    sel = SelectKBest(chi2, k=0)  # default output -> numpy
+    with pytest.warns(UserWarning):
+        X_out = sel.fit_transform(X, y)
+
+    assert isinstance(X_out, np.ndarray), "Empty selection must yield numpy.ndarray by default"
+    assert X_out.shape == (X.shape[0], 0)

EOF_114329324912
: '>>>>> Start Test Output'
pytest -rA sklearn/feature_selection/tests/test_dataframe_output_preserve_dtypes.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout f9a1cf072da9d7375d6c2163f68a6038b13b310f sklearn/feature_selection/tests/test_dataframe_output_preserve_dtypes.py
