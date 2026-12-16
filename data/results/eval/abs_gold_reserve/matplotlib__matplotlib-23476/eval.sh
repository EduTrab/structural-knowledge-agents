#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff 33a0599711d26dc2b79f851c6daed4947df7c167
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .
git checkout 33a0599711d26dc2b79f851c6daed4947df7c167 lib/matplotlib/tests/test_unpickling_dpi_ratio.py
git apply -v - <<'EOF_114329324912'
diff --git a/lib/matplotlib/tests/test_unpickling_dpi_ratio.py b/lib/matplotlib/tests/test_unpickling_dpi_ratio.py
new file mode 100644
index 0000000000..cc1a8e3d22
--- /dev/null
+++ b/lib/matplotlib/tests/test_unpickling_dpi_ratio.py
@@ -0,0 +1,104 @@
+import pickle
+import pytest
+
+from matplotlib.figure import Figure
+
+
+def test_unpickle_with_device_pixel_ratio_basic():
+    # Original scenario: dpi scaled by device pixel ratio, restored on unpickle
+    fig = Figure(dpi=42)
+    # Canvas is attached on Figure creation; set device pixel ratio
+    fig.canvas._set_device_pixel_ratio(7)
+    assert fig.dpi == 42 * 7
+    fig2 = pickle.loads(pickle.dumps(fig))
+    assert fig2.dpi == 42
+
+
+def test_unpickle_preserves_dpi_without_ratio():
+    # If device pixel ratio is never changed, dpi should be preserved across pickle
+    fig = Figure(dpi=77)
+    assert fig.dpi == 77
+    fig2 = pickle.loads(pickle.dumps(fig))
+    assert fig2.dpi == 77
+
+
+def test_unpickle_resets_multiple_ratio_changes():
+    # If device pixel ratio changes multiple times, dpi should still reset to original
+    fig = Figure(dpi=50)
+    fig.canvas._set_device_pixel_ratio(2)
+    assert fig.dpi == 100
+    fig.canvas._set_device_pixel_ratio(3)
+    assert fig.dpi == 150
+    fig2 = pickle.loads(pickle.dumps(fig))
+    assert fig2.dpi == 50
+
+
+def test_unpickle_resets_noninteger_ratio():
+    # Non-integer device pixel ratios should also be handled and reset on unpickle
+    fig = Figure(dpi=40)
+    fig.canvas._set_device_pixel_ratio(1.5)
+    assert fig.dpi == pytest.approx(60.0)
+    fig2 = pickle.loads(pickle.dumps(fig))
+    assert fig2.dpi == 40
+
+
+def test_unpickle_after_ratio_then_reset_to_one():
+    # If ratio is set and then reset to 1, dpi equals original; unpickling preserves it
+    fig = Figure(dpi=60)
+    fig.canvas._set_device_pixel_ratio(2)
+    assert fig.dpi == 120
+    fig.canvas._set_device_pixel_ratio(1)
+    assert fig.dpi == 60
+    fig2 = pickle.loads(pickle.dumps(fig))
+    assert fig2.dpi == 60
+
+
+def test_repeated_pickle_roundtrip_does_not_accumulate_ratio():
+    # Repeated pickle/unpickle should not accumulate any ratio-related DPI changes
+    fig = Figure(dpi=35)
+    fig.canvas._set_device_pixel_ratio(3)
+    assert fig.dpi == 105
+    # After unpickling, dpi should be reset to original and remain stable
+    for _ in range(5):
+        fig = pickle.loads(pickle.dumps(fig))
+        assert fig.dpi == 35
+
+
+def test_set_ratio_again_after_unpickle_scales_from_restored_original():
+    # After unpickling (which restores dpi to original), setting ratio should scale from that
+    fig = Figure(dpi=35)
+    fig.canvas._set_device_pixel_ratio(3)
+    assert fig.dpi == 105
+    fig2 = pickle.loads(pickle.dumps(fig))
+    # After unpickle, original dpi should be restored, and canvas re-attached with _original_dpi updated
+    assert fig2.dpi == 35
+    fig2.canvas._set_device_pixel_ratio(2)
+    assert fig2.dpi == 70
+
+
+if __name__ == "__main__":
+    # Allow running this test module directly for debugging
+    import pytest as _pytest
+    raise SystemExit(_pytest.main([__file__]))
+def test_unpickle_restores_high_dpi_even_if_rcparams_lower():
+    # Ensure that original dpi higher than rcParams['figure.dpi'] is preserved on unpickle
+    import matplotlib as mpl
+    old_dpi = mpl.rcParams['figure.dpi']
+    try:
+        mpl.rcParams['figure.dpi'] = 50  # Lower than the figure's original dpi
+        fig = Figure(dpi=120)
+        # Apply device pixel ratio scaling
+        fig.canvas._set_device_pixel_ratio(2)
+        assert fig.dpi == 240
+        # After pickle/unpickle, dpi should be restored to the original (120), not clamped to 50
+        fig2 = pickle.loads(pickle.dumps(fig))
+        assert fig2.dpi == 120
+    finally:
+        mpl.rcParams['figure.dpi'] = old_dpi
+def test_unpickle_resets_subunity_ratio_to_original():
+    # Ratios below 1 should reduce DPI temporarily, but original DPI must be restored on unpickle
+    fig = Figure(dpi=80)
+    fig.canvas._set_device_pixel_ratio(0.5)
+    assert fig.dpi == pytest.approx(40.0)
+    fig2 = pickle.loads(pickle.dumps(fig))
+    assert fig2.dpi == 80

EOF_114329324912
: '>>>>> Start Test Output'
pytest -rA lib/matplotlib/tests/test_unpickling_dpi_ratio.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 33a0599711d26dc2b79f851c6daed4947df7c167 lib/matplotlib/tests/test_unpickling_dpi_ratio.py
