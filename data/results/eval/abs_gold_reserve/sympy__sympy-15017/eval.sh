#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff 6810dee426943c1a2fe85b5002dd0d4cf2246a05
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .
git checkout 6810dee426943c1a2fe85b5002dd0d4cf2246a05 sympy/tensor/array/tests/test_len_rank0_arrays.py
git apply -v - <<'EOF_114329324912'
diff --git a/sympy/tensor/array/tests/test_len_rank0_arrays.py b/sympy/tensor/array/tests/test_len_rank0_arrays.py
new file mode 100644
index 000000000..64d79adc8
--- /dev/null
+++ b/sympy/tensor/array/tests/test_len_rank0_arrays.py
@@ -0,0 +1,100 @@
+from sympy.tensor.array.dense_ndim_array import ImmutableDenseNDimArray, MutableDenseNDimArray
+from sympy import Array
+from sympy.utilities.pytest import raises
+from sympy.abc import x
+
+
+def test_len_and_indexing_rank0_scalar_array():
+    # Using the Array alias (ImmutableDenseNDimArray)
+    a = Array(x)
+    assert a.shape == ()
+    assert a.rank() == 0
+    # len should be 1 for rank-0 arrays (number of elements)
+    assert len(a) == 1
+    # Iteration should yield exactly one element
+    assert list(a) == [x]
+    # Indexing
+    assert a[()] == x
+    assert a[0] == x
+    # Out of range
+    raises(ValueError, lambda: a[1])
+
+
+def test_len_product_of_shape_including_zero_dims():
+    # Shapes with zero-sized dimensions should have length 0
+    cases = [
+        ([], (0,), 0),
+        ([], (0, 0), 0),
+        ([], (0, 3), 0),
+        ([], (3, 0), 0),
+        # Non-zero product
+        (list(range(6)), (1, 2, 3), 6),
+        # Explicit scalar shape
+        ([x], (), 1),
+    ]
+    for data, shape, expected_len in cases:
+        arr = ImmutableDenseNDimArray(data, shape=shape)
+        assert arr.shape == shape
+        assert arr.rank() == len(shape)
+        assert len(arr) == expected_len
+        assert len(list(arr)) == expected_len
+        if expected_len == 0:
+            assert list(arr) == []
+            # Any flat index should be out of range
+            raises(ValueError, lambda: arr[0])
+            # For multi-index, using zeros should be out of border for zero-sized dims
+            if shape:
+                idx = tuple(0 for _ in shape)
+                raises(ValueError, lambda: arr[idx])
+        else:
+            # Spot-check first element for non-empty arrays
+            # For scalar shape, both () and 0 should access the element
+            if shape == ():
+                assert arr[()] == data[0]
+                assert arr[0] == data[0]
+            else:
+                assert arr[0] == data[0]
+
+
+def test_rank0_reshape_to_unit_size_shapes():
+    a = ImmutableDenseNDimArray(x)  # shape ()
+    # Reshape to shapes with product 1 should work and preserve element
+    for newshape in [(1,), (1, 1), (1, 1, 1)]:
+        b = a.reshape(*newshape)
+        assert b.shape == newshape
+        assert b.rank() == len(newshape)
+        assert len(b) == 1
+        assert list(b) == [x]
+
+
+def test_tomatrix_with_unit_and_zero_shapes():
+    # From scalar reshaped to (1,1)
+    a = ImmutableDenseNDimArray(x).reshape(1, 1)
+    m = a.tomatrix()
+    assert m.shape == a.shape
+    assert m[0, 0] == x
+
+    # Rank-2 zero-size shape
+    z = ImmutableDenseNDimArray([], shape=(0, 0))
+    assert z.rank() == 2
+    assert len(z) == 0
+    zm = z.tomatrix()
+    assert zm.shape == z.shape
+    # Matrix should be empty
+    assert list(z) == []
+
+
+def test_mutable_dense_creation_zero_and_nonzero_shapes():
+    # Zero-sized dimension mutable array
+    m0 = MutableDenseNDimArray([], shape=(0,))
+    assert m0.shape == (0,)
+    assert m0.rank() == 1
+    assert len(m0) == 0
+    assert list(m0) == []
+    # Non-zero sized mutable array
+    m1 = MutableDenseNDimArray([x], shape=(1,))
+    assert m1.shape == (1,)
+    assert m1.rank() == 1
+    assert len(m1) == 1
+    assert list(m1) == [x]
+    assert m1[0] == x

EOF_114329324912
: '>>>>> Start Test Output'
PYTHONWARNINGS='ignore::UserWarning,ignore::SyntaxWarning' bin/test -C --verbose sympy/tensor/array/tests/test_len_rank0_arrays.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 6810dee426943c1a2fe85b5002dd0d4cf2246a05 sympy/tensor/array/tests/test_len_rank0_arrays.py
