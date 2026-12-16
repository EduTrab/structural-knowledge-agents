#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff 51ef2a66c4e0896eab7d2b03e3dfb3963e338e3c
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .
git checkout 51ef2a66c4e0896eab7d2b03e3dfb3963e338e3c xarray/tests/test_loc_dim_name_collisions.py
git apply -v - <<'EOF_114329324912'
diff --git a/xarray/tests/test_loc_dim_name_collisions.py b/xarray/tests/test_loc_dim_name_collisions.py
new file mode 100644
index 00000000..bfbe9559
--- /dev/null
+++ b/xarray/tests/test_loc_dim_name_collisions.py
@@ -0,0 +1,64 @@
+import numpy as np
+import pytest
+import xarray as xr
+
+def make_da_with_dim2_name(dim2_name):
+    data = np.array([[0, 0], [1, 1]])
+    da = xr.DataArray(
+        data,
+        dims=["dim1", dim2_name],
+        coords={"dim1": ["x", "y"], dim2_name: ["a", "b"]},
+    )
+    return da
+
+def test_loc_dim_name_collision_with_sel_params_method():
+    da = make_da_with_dim2_name("method")
+    np.testing.assert_array_equal(
+        da.loc[dict(dim1=["x", "y"], method=["a"])], [[0], [1]]
+    )
+    # scalar selection
+    assert da.loc[dict(dim1="x", method="a")].item() == 0
+    assert da.loc[dict(dim1="y", method="b")].item() == 1
+
+@pytest.mark.parametrize("dim2_name", ["method", "tolerance", "drop", "indexers"])
+def test_loc_dim_name_collision_list_selection(dim2_name):
+    da = make_da_with_dim2_name(dim2_name)
+    # select a single label on the second dim using a list to preserve dimension
+    out = da.loc[{ "dim1": ["x", "y"], dim2_name: ["a"] }]
+    assert set(out.dims) == {"dim1", dim2_name}
+    assert out.sizes["dim1"] == 2 and out.sizes[dim2_name] == 1
+    np.testing.assert_array_equal(out.values, np.array([[0], [1]]))
+
+@pytest.mark.parametrize("dim2_name", ["method", "tolerance", "drop", "indexers"])
+def test_loc_dim_name_collision_scalar_then_all(dim2_name):
+    da = make_da_with_dim2_name(dim2_name)
+    # select all on one dim via slice and a scalar on the other
+    out = da.loc[{ "dim1": slice("x", "y"), dim2_name: "b" }]
+    assert out.dims == ("dim1",)
+    np.testing.assert_array_equal(out.values, np.array([0, 1]))
+
+def test_loc_dim_name_collision_tuple_positional_with_method():
+    da = make_da_with_dim2_name("method")
+    # positional tuple indexer should route through .sel without kwarg collisions
+    assert da.loc[("x", "a")].item() == 0
+    # list on second axis
+    out = da.loc[("x", ["a", "b"])]
+    assert out.dims == ("method",)
+    np.testing.assert_array_equal(out.values, np.array([0, 0]))
+
+def test_loc_dim_name_collision_slices_with_method():
+    da = make_da_with_dim2_name("method")
+    out = da.loc[{ "dim1": slice("x", "y"), "method": slice("a", "b") }]
+    assert set(out.dims) == {"dim1", "method"}
+    np.testing.assert_array_equal(out.values, np.array([[0, 0], [1, 1]]))
+
+def test_loc_setitem_with_method_dim():
+    da = make_da_with_dim2_name("method")
+    # assign using .loc where dim name collides; ensure it does not error and mutates as expected
+    da.loc[dict(dim1="x", method="b")] = 7
+    assert da.loc[dict(dim1="x", method="b")].item() == 7
+    # other elements remain unchanged
+    assert da.loc[dict(dim1="x", method="a")].item() == 0
+    assert da.loc[dict(dim1="y", method="a")].item() == 1
+    assert da.loc[dict(dim1="y", method="b")].item() == 1
+

EOF_114329324912
: '>>>>> Start Test Output'
pytest -rA xarray/tests/test_loc_dim_name_collisions.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 51ef2a66c4e0896eab7d2b03e3dfb3963e338e3c xarray/tests/test_loc_dim_name_collisions.py
