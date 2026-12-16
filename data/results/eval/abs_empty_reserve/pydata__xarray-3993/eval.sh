#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff 8cc34cb412ba89ebca12fc84f76a9e452628f1bc
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .
git checkout 8cc34cb412ba89ebca12fc84f76a9e452628f1bc xarray/tests/test_integrate_coord_param.py
git apply -v - <<'EOF_114329324912'
diff --git a/xarray/tests/test_integrate_coord_param.py b/xarray/tests/test_integrate_coord_param.py
new file mode 100644
index 00000000..fc9f2d6f
--- /dev/null
+++ b/xarray/tests/test_integrate_coord_param.py
@@ -0,0 +1,104 @@
+
+import numpy as np
+import pandas as pd
+import pytest
+import xarray as xr
+
+def make_simple_da(dask=False):
+    x = np.linspace(0.0, 3.0, 4)  # 0,1,2,3
+    y = np.array([10.0, 20.0, 30.0])
+    data = np.arange(12.0).reshape(4,3)  # shape (x,y)
+    da = xr.DataArray(
+        data,
+        dims=("x","y"),
+        coords={"x": x, "y": y},
+        name="a",
+    )
+    if dask:
+        try:
+            import dask.array as da_np  # noqa
+            da = da.chunk({"x":2})
+        except Exception:
+            pass
+    return da
+
+@pytest.mark.parametrize("dask", [False, True])
+def test_dataarray_integrate_coord_equivalence_and_warning(dask):
+    da = make_simple_da(dask)
+    # Positional argument should map to coord
+    res_pos = da.integrate("x")
+    # Explicit coord kw
+    res_coord = da.integrate(coord="x")
+    # Backward-compat: dim kw with FutureWarning
+    with pytest.warns(FutureWarning):
+        res_dim = da.integrate(dim="x")
+    # All equal
+    xr.testing.assert_allclose(res_pos, res_coord)
+    xr.testing.assert_allclose(res_coord, res_dim)
+
+def test_dataarray_integrate_both_dim_and_coord_raises():
+    da = make_simple_da()
+    with pytest.raises(ValueError):
+        da.integrate(coord="x", dim="x")
+
+@pytest.mark.parametrize("seq_type", [list, tuple])
+def test_dataarray_integrate_multiple_coords_sequence(seq_type):
+    # Create separable function f(x,y)=x+y
+    x = np.linspace(0.0, 3.0, 4)
+    y = np.linspace(0.0, 2.0, 3)
+    X, Y = np.meshgrid(x, y, indexing="ij")
+    data = X + Y
+    da = xr.DataArray(data, dims=("x","y"), coords={"x": x, "y": y}, name="f")
+    # Integrate along both coords; result should be scalar
+    res = da.integrate(coord=seq_type(("x","y")))
+    assert isinstance(res, xr.DataArray)
+    assert res.ndim == 0
+    # Compare to numpy.trapz twice for correctness
+    tmp = np.trapz(data, x=x, axis=0)
+    expected = np.trapz(tmp, x=y, axis=0)
+    np.testing.assert_allclose(res.values, expected)
+
+def test_dataarray_integrate_invalid_coord_raises():
+    da = make_simple_da()
+    # Non-existent coord should raise
+    with pytest.raises(Exception):
+        da.integrate(coord="not_a_coord")
+    # 2D coord case should raise
+    x2 = np.arange(12.0).reshape(4,3)
+    da2 = xr.DataArray(
+        np.arange(12.0).reshape(4,3),
+        dims=("x","y"),
+        coords={"x": np.arange(4.0), "y": np.arange(3.0), "x2d": (("x","y"), x2)},
+        name="b",
+    )
+    with pytest.raises(ValueError):
+        da2.integrate(coord="x2d")
+
+def test_dataarray_integrate_datetime_unit_with_coord():
+    # datetime64[ns] axis with hourly spacing; integrate a constant along time
+    time = pd.date_range("2000-01-01", periods=4, freq="H")
+    da = xr.DataArray(
+        np.ones((4,)), dims=("time",), coords={"time": time}, name="ones"
+    )
+    # Integrate with datetime_unit in seconds: 3 intervals * 3600s = 10800s
+    res_s = da.integrate(coord="time", datetime_unit="s")
+    assert res_s.item() == pytest.approx(10800.0)
+    # Minutes: 3 intervals * 60m = 180m
+    res_m = da.integrate(coord="time", datetime_unit="m")
+    assert res_m.item() == pytest.approx(180.0)
+
+def test_dataset_integrate_coord_signature_and_equivalence():
+    da = make_simple_da()
+    ds = da.to_dataset()
+    # Dataset.integrate with coord kw
+    res_ds = ds.integrate(coord="x")
+    # Compare to DataArray.integrate with coord then to_dataset
+    res_da = da.integrate(coord="x").to_dataset(name="a")
+    xr.testing.assert_allclose(res_ds["a"], res_da["a"])
+
+def test_dataset_integrate_positional_coord():
+    da = make_simple_da()
+    ds = da.to_dataset()
+    res_pos = ds.integrate("x")
+    res_kw = ds.integrate(coord="x")
+    xr.testing.assert_allclose(res_pos["a"], res_kw["a"])

EOF_114329324912
: '>>>>> Start Test Output'
pytest -rA xarray/tests/test_integrate_coord_param.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 8cc34cb412ba89ebca12fc84f76a9e452628f1bc xarray/tests/test_integrate_coord_param.py
