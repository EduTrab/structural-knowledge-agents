#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff a3e2897bfaf9eaac1d6649da535c4e721c89fa69
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .
git checkout a3e2897bfaf9eaac1d6649da535c4e721c89fa69 lib/matplotlib/tests/test_hist_range_density_ext.py
git apply -v - <<'EOF_114329324912'
diff --git a/lib/matplotlib/tests/test_hist_range_density_ext.py b/lib/matplotlib/tests/test_hist_range_density_ext.py
new file mode 100644
index 000000000..d95fa0fa2
--- /dev/null
+++ b/lib/matplotlib/tests/test_hist_range_density_ext.py
@@ -0,0 +1,111 @@
+import numpy as np
+import matplotlib.pyplot as plt
+import pytest
+
+def test_hist_range_and_density():
+    # Original minimal test from PR
+    np.random.seed(0)
+    _, bins, _ = plt.hist(np.random.rand(10), "auto", range=(0, 1), density=True)
+    plt.close('all')
+    assert bins[0] == 0
+    assert bins[-1] == 1
+
+def test_hist_range_and_density_integer_bins():
+    np.random.seed(1)
+    _, bins, _ = plt.hist(np.random.rand(100), bins=5, range=(0, 1), density=True)
+    plt.close('all')
+    assert bins[0] == 0
+    assert bins[-1] == 1
+    assert len(bins) == 6  # 5 bins -> 6 edges
+
+@pytest.mark.parametrize("binspec", ["auto", "fd", "scott", "doane", "sturges", "rice", "sqrt"])
+def test_hist_range_and_density_various_binnings(binspec):
+    np.random.seed(2)
+    data = np.random.rand(200)  # ensure enough data for all rules
+    _, bins, _ = plt.hist(data, bins=binspec, range=(0, 1), density=True)
+    plt.close('all')
+    assert bins[0] == 0
+    assert bins[-1] == 1
+
+def test_hist_range_and_density_with_weights():
+    np.random.seed(3)
+    data = np.random.rand(50)
+    weights = np.linspace(1.0, 2.0, len(data))
+    _, bins, _ = plt.hist(data, bins=7, range=(0, 1), density=True, weights=weights)
+    plt.close('all')
+    assert bins[0] == 0
+    assert bins[-1] == 1
+    assert len(bins) == 8  # 7 bins -> 8 edges
+
+def test_hist_range_and_density_multiple_datasets():
+    np.random.seed(4)
+    data1 = np.random.rand(150)
+    data2 = np.random.rand(75)
+    # Multiple datasets, not stacked: common bins should respect range.
+    _, bins, _ = plt.hist([data1, data2], bins='auto', range=(0, 1), density=True, stacked=False)
+    plt.close('all')
+    assert bins[0] == 0
+    assert bins[-1] == 1
+
+def test_hist_range_and_density_nonunit_range():
+    np.random.seed(5)
+    data = np.random.randn(300) * 1.5 + 0.5  # Spread across [-2, 3]
+    _, bins, _ = plt.hist(data, bins=10, range=(-2, 3), density=True)
+    plt.close('all')
+    assert bins[0] == -2
+    assert bins[-1] == 3
+    assert len(bins) == 11  # 10 bins -> 11 edges
+
+def test_hist_range_and_density_with_nan_values():
+    np.random.seed(6)
+    data = np.random.rand(100)
+    data[::10] = np.nan  # insert NaNs
+    _, bins, _ = plt.hist(data, bins='auto', range=(0, 1), density=True)
+    plt.close('all')
+    assert bins[0] == 0
+    assert bins[-1] == 1
+
+def test_hist_range_and_density_data_outside_range():
+    # All data outside specified range; bins should still respect the given range.
+    data = np.array([1.5, 2.0, 2.5, 3.0])
+    _, bins, _ = plt.hist(data, bins=4, range=(0, 1), density=True)
+    plt.close('all')
+    assert bins[0] == 0
+    assert bins[-1] == 1
+    assert len(bins) == 5  # 4 bins -> 5 edges
+
+def test_hist_range_and_density_python_list_input():
+    np.random.seed(7)
+    data = list(np.random.rand(120))
+    _, bins, _ = plt.hist(data, bins=6, range=(0, 1), density=True)
+    plt.close('all')
+    assert bins[0] == 0
+    assert bins[-1] == 1
+    assert len(bins) == 7
+
+def test_hist_range_and_density_boolean_input():
+    # Boolean data; histogram should still respect range edges.
+    data = np.array([True, False, True, True, False, False], dtype=bool)
+    _, bins, _ = plt.hist(data, bins=2, range=(0, 1), density=True)
+    plt.close('all')
+    assert bins[0] == 0
+    assert bins[-1] == 1
+    assert len(bins) == 3
+def test_hist_density_normalization_with_auto_and_range():
+    np.random.seed(10)
+    data = np.random.rand(1000)
+    h, bins, _ = plt.hist(data, bins="auto", range=(0, 1), density=True)
+    area = np.sum(h * np.diff(bins))
+    plt.close('all')
+    # Check range respected and normalization correct
+    assert bins[0] == 0
+    assert bins[-1] == 1
+    assert area == pytest.approx(1.0, rel=1e-7, abs=1e-7)
+def test_hist_range_and_density_auto_nonunit_range_respected():
+    np.random.seed(123)
+    # Even if data lies outside the given range, the histogram edges must respect the user-provided range.
+    data = np.random.rand(200)
+    _, bins, _ = plt.hist(data, bins='auto', range=(2, 5), density=True)
+    plt.close('all')
+    assert bins[0] == 2
+    assert bins[-1] == 5

EOF_114329324912
: '>>>>> Start Test Output'
pytest -rA lib/matplotlib/tests/test_hist_range_density_ext.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout a3e2897bfaf9eaac1d6649da535c4e721c89fa69 lib/matplotlib/tests/test_hist_range_density_ext.py
