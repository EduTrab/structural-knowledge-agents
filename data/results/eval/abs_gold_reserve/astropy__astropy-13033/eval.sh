#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff 298ccb478e6bf092953bca67a3d29dc6c35f6752
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .[test] --verbose
git checkout 298ccb478e6bf092953bca67a3d29dc6c35f6752 astropy/timeseries/tests/test_required_columns_messages.py
git apply -v - <<'EOF_114329324912'
diff --git a/astropy/timeseries/tests/test_required_columns_messages.py b/astropy/timeseries/tests/test_required_columns_messages.py
new file mode 100644
index 000000000..d918eab3f
--- /dev/null
+++ b/astropy/timeseries/tests/test_required_columns_messages.py
@@ -0,0 +1,83 @@
+# Licensed under a 3-clause BSD style license - see LICENSE.rst
+
+import pytest
+from astropy.table import Column
+from astropy.time import Time
+from astropy.timeseries.sampled import TimeSeries
+
+def make_simple_ts():
+    times = Time([1, 2, 3], format='unix')
+    ts = TimeSeries(time=times, data=[[10, 20, 30], [0.1, 0.2, 0.3]], names=['a', 'b'])
+    return ts
+
+def test_remove_nonfirst_required_column_multiple_required():
+    ts = make_simple_ts()
+    ts._required_columns = ['time', 'a']
+    with pytest.raises(ValueError) as exc:
+        ts.remove_column('a')
+    msg = str(exc.value)
+    assert "object is invalid" in msg
+    assert "expected" in msg and "found" in msg
+    assert "first column" in msg
+    assert "'time'" in msg and "'a'" in msg and "'b'" in msg
+
+def test_keep_columns_violate_multiple_required_second_col():
+    ts = make_simple_ts()
+    ts._required_columns = ['time', 'a']
+    with pytest.raises(ValueError) as exc:
+        ts.keep_columns(['time', 'b'])
+    msg = str(exc.value)
+    assert "expected" in msg and "found" in msg
+    assert "first column" in msg
+    assert "'time'" in msg and "'a'" in msg and "'b'" in msg
+
+def test_multiple_required_mismatch_third_column():
+    ts = make_simple_ts()
+    ts._required_columns = ['time', 'a', 'c']
+    with pytest.raises(ValueError) as exc:
+        ts.keep_columns(['time', 'a', 'b'])
+    msg = str(exc.value)
+    assert "expected" in msg and "found" in msg
+    assert "first column" in msg
+    assert "'time'" in msg and "'a'" in msg and "'c'" in msg and "'b'" in msg
+
+def test_no_columns_single_required_message():
+    times = Time([1, 2, 3], format='unix')
+    ts = TimeSeries(time=times)
+    with pytest.raises(ValueError) as exc:
+        ts.remove_column('time')
+    msg = str(exc.value)
+    assert "expected" in msg and "first column" in msg
+    assert "'time'" in msg
+    assert "no columns" in msg
+
+def test_no_columns_multiple_required_message():
+    times = Time([1, 2, 3], format='unix')
+    ts = TimeSeries(time=times)
+    ts._required_columns = ['time', 'flux']
+    with pytest.raises(ValueError) as exc:
+        ts.remove_column('time')
+    msg = str(exc.value)
+    assert "expected" in msg and "first column" in msg
+    assert "'time'" in msg
+    assert "no columns" in msg
+
+def test_relax_mode_invalid_first_column_with_multiple_required():
+    ts = TimeSeries()
+    ts._required_columns = ['time', 'a']
+    with pytest.raises(ValueError) as exc:
+        ts.add_column(Column([1, 2, 3], name='flux'), index=0)
+    msg = str(exc.value)
+    assert "expected" in msg and "found" in msg
+    assert "first column" in msg
+    assert "'time'" in msg and "'flux'" in msg
+def test_required_columns_tuple_message_formatting():
+    # Ensure error messages remain informative when required_columns is a tuple
+    ts = make_simple_ts()
+    ts._required_columns = ('time', 'a')  # tuple instead of list
+    with pytest.raises(ValueError) as exc:
+        ts.remove_column('a')  # removing a required column triggers the check
+    msg = str(exc.value)
+    assert "expected" in msg and "found" in msg and "first column" in msg
+    # The message should include both required names to be informative
+    assert "'time'" in msg and "'a'" in msg

EOF_114329324912
: '>>>>> Start Test Output'
pytest -rA astropy/timeseries/tests/test_required_columns_messages.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 298ccb478e6bf092953bca67a3d29dc6c35f6752 astropy/timeseries/tests/test_required_columns_messages.py
