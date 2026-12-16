#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff 586f4318ffcdfbd9a1093f35ad43e81983740b66
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -v --no-use-pep517 --no-build-isolation -e .
git checkout 586f4318ffcdfbd9a1093f35ad43e81983740b66 sklearn/compose/tests/test_column_transformer_remainder_set_output_extra.py
git apply -v - <<'EOF_114329324912'
diff --git a/sklearn/compose/tests/test_column_transformer_remainder_set_output_extra.py b/sklearn/compose/tests/test_column_transformer_remainder_set_output_extra.py
new file mode 100644
index 000000000..b2afea6a8
--- /dev/null
+++ b/sklearn/compose/tests/test_column_transformer_remainder_set_output_extra.py
@@ -0,0 +1,124 @@
+import numpy as np
+import pytest
+
+from sklearn.compose import make_column_transformer, make_column_selector
+from sklearn.feature_selection import VarianceThreshold
+from sklearn.pipeline import Pipeline
+
+
+def _make_df(pd):
+    # Simple mixed-type DataFrame with non-constant variance columns
+    return pd.DataFrame({"a": [True, False, True], "b": [1, 2, 3]})
+
+
+def test_remainder_set_output_pipeline_estimator():
+    """Check that set_output is applied to a remainder that is an estimator (Pipeline)."""
+    pd = pytest.importorskip("pandas")
+    df = _make_df(pd)
+
+    ct = make_column_transformer(
+        (VarianceThreshold(), make_column_selector(dtype_include=bool)),
+        remainder=Pipeline([("vt", VarianceThreshold())]),
+        verbose_feature_names_out=False,
+    )
+
+    # Ensure pandas output is respected for the remainder estimator as well
+    ct.set_output(transform="pandas")
+    out = ct.fit_transform(df)
+    pd.testing.assert_frame_equal(out, df)
+
+    # Switching back to default should yield ndarray
+    ct.set_output(transform="default")
+    out_default = ct.fit_transform(df)
+    assert isinstance(out_default, np.ndarray)
+    assert out_default.shape == (3, 2)
+
+
+def test_remainder_set_output_called_after_fit():
+    """Calling set_output after fitting should also update the remainder estimator."""
+    pd = pytest.importorskip("pandas")
+    df = _make_df(pd)
+
+    ct = make_column_transformer(
+        (VarianceThreshold(), make_column_selector(dtype_include=bool)),
+        remainder=VarianceThreshold(),
+        verbose_feature_names_out=False,
+    )
+
+    # Fit first without set_output
+    ct.fit(df)
+    # Now request pandas output; remainder estimator should comply as well
+    ct.set_output(transform="pandas")
+    out = ct.transform(df)
+    pd.testing.assert_frame_equal(out, df)
+
+    # Switch back to default and check ndarray output
+    ct.set_output(transform="default")
+    out_default = ct.transform(df)
+    assert isinstance(out_default, np.ndarray)
+    assert out_default.shape == (3, 2)
+
+
+def test_remainder_passthrough_with_pandas_output():
+    """Non-estimator remainder='passthrough' should work seamlessly with pandas output."""
+    pd = pytest.importorskip("pandas")
+    df = _make_df(pd)
+
+    ct = make_column_transformer(
+        (VarianceThreshold(), make_column_selector(dtype_include=bool)),
+        remainder="passthrough",
+        verbose_feature_names_out=False,
+    ).set_output(transform="pandas")
+
+    out = ct.fit_transform(df)
+    # No values are changed by VarianceThreshold here; order should be ['a', 'b']
+    pd.testing.assert_frame_equal(out, df)
+
+
+def test_remainder_drop_with_pandas_output():
+    """Remainder='drop' should drop non-selected columns and still respect pandas output."""
+    pd = pytest.importorskip("pandas")
+    df = _make_df(pd)
+
+    ct = make_column_transformer(
+        (VarianceThreshold(), make_column_selector(dtype_include=bool)),
+        remainder="drop",
+        verbose_feature_names_out=False,
+    ).set_output(transform="pandas")
+
+    out = ct.fit_transform(df)
+    expected = df[["a"]]
+    pd.testing.assert_frame_equal(out, expected)
+def test_remainder_set_output_propagates_default_mode():
+    """After setting pandas output, switching back to default must update remainder."""
+    pd = pytest.importorskip("pandas")
+    df = _make_df(pd)
+
+    # Simple estimator as remainder
+    ct = make_column_transformer(
+        (VarianceThreshold(), make_column_selector(dtype_include=bool)),
+        remainder=VarianceThreshold(),
+        verbose_feature_names_out=False,
+    )
+    # Set to pandas, ensure remainder config updated
+    ct.set_output(transform="pandas")
+    assert getattr(ct.remainder, "_sklearn_output_config", {}).get("transform") == "pandas"
+    # Switch back to default, remainder config must be updated accordingly
+    ct.set_output(transform="default")
+    assert getattr(ct.remainder, "_sklearn_output_config", {}).get("transform") == "default"
+
+    # Also validate with an estimator that supports set_output explicitly
+    from sklearn.preprocessing import OneHotEncoder
+    ct_ohe = make_column_transformer(
+        (VarianceThreshold(), make_column_selector(dtype_include=bool)),
+        remainder=OneHotEncoder(sparse_output=False, handle_unknown="ignore"),
+        verbose_feature_names_out=False,
+    )
+    ct_ohe.set_output(transform="pandas")
+    assert getattr(ct_ohe.remainder, "_sklearn_output_config", {}).get("transform") == "pandas"
+    ct_ohe.set_output(transform="default")
+    assert getattr(ct_ohe.remainder, "_sklearn_output_config", {}).get("transform") == "default"
+
+    # Sanity check: transformation after switching back to default yields ndarray
+    out_default_ohe = ct_ohe.fit(df).transform(df)
+    assert isinstance(out_default_ohe, np.ndarray)

EOF_114329324912
: '>>>>> Start Test Output'
pytest -rA sklearn/compose/tests/test_column_transformer_remainder_set_output_extra.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 586f4318ffcdfbd9a1093f35ad43e81983740b66 sklearn/compose/tests/test_column_transformer_remainder_set_output_extra.py
