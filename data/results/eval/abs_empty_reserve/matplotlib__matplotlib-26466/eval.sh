#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff 3dd06a46750d174f821df5377996f493f1af4ebb
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .
git checkout 3dd06a46750d174f821df5377996f493f1af4ebb lib/matplotlib/tests/test_text_copy_inputs.py
git apply -v - <<'EOF_114329324912'
diff --git a/lib/matplotlib/tests/test_text_copy_inputs.py b/lib/matplotlib/tests/test_text_copy_inputs.py
new file mode 100644
index 0000000000..cfdfd21c77
--- /dev/null
+++ b/lib/matplotlib/tests/test_text_copy_inputs.py
@@ -0,0 +1,161 @@
+import numpy as np
+import matplotlib.pyplot as plt
+from matplotlib.testing.decorators import check_figures_equal
+from matplotlib.text import OffsetFrom
+
+
+@check_figures_equal(extensions=["png"])
+def test_annotate_xy_array_mutation_does_not_affect_artist(fig_test, fig_ref):
+    # In fig_test, create two arrows using arrays and then mutate the arrays.
+    # With the fix, mutating the original arrays must not change the arrow positions.
+    ax_t = fig_test.add_subplot()
+    ax_t.set_xlim(-5, 5)
+    ax_t.set_ylim(-3, 3)
+
+    # Arrow 1: pass arrays directly, then mutate source arrays.
+    xy0 = np.array([-4., 1.])
+    xyf = np.array([-1., 1.])
+    ax_t.annotate('', xy=xy0, xytext=xyf, arrowprops=dict(arrowstyle='<->'))
+    xy0[1] = 3  # Should NOT affect the annotation.
+
+    # Arrow 2: pass a copy explicitly, mutate source arrays after.
+    xy0b = np.array([1., 1.])
+    xyfb = np.array([4., 1.])
+    ax_t.annotate('', xy=xy0b.copy(), xytext=xyfb, arrowprops=dict(arrowstyle='<->'))
+    xy0b[1] = 3  # Copy ensures no change.
+
+    # In fig_ref, both arrows use copies, so later mutation cannot affect them.
+    ax_r = fig_ref.add_subplot()
+    ax_r.set_xlim(-5, 5)
+    ax_r.set_ylim(-3, 3)
+
+    xy0_ref = np.array([-4., 1.])
+    xyf_ref = np.array([-1., 1.])
+    ax_r.annotate('', xy=xy0_ref.copy(), xytext=xyf_ref, arrowprops=dict(arrowstyle='<->'))
+    xy0_ref[1] = 3
+
+    xy0b_ref = np.array([1., 1.])
+    xyfb_ref = np.array([4., 1.])
+    ax_r.annotate('', xy=xy0b_ref.copy(), xytext=xyfb_ref, arrowprops=dict(arrowstyle='<->'))
+    xy0b_ref[1] = 3
+
+
+@check_figures_equal(extensions=["png"])
+def test_offsetfrom_copies_refcoord_points(fig_test, fig_ref):
+    # Ensure OffsetFrom copies the ref_coord array when using default "points" unit.
+    # Changing the original array after creation should not move the annotation.
+    ax_t = fig_test.add_subplot()
+    l_t, = ax_t.plot([0, 2], [0, 2])
+    of_xy = np.array([0.5, 0.5])  # Middle of the line in data coordinates
+    ax_t.annotate("foo", textcoords=OffsetFrom(l_t, of_xy), xytext=(10, 0), xy=(0, 0))
+    # Mutate after creating the text transform; should not affect position.
+    of_xy[:] = 1
+
+    ax_r = fig_ref.add_subplot()
+    l_r, = ax_r.plot([0, 2], [0, 2])
+    of_xy_ref = np.array([0.5, 0.5])
+    # Explicitly pass a copy to ensure immutability in the reference figure.
+    ax_r.annotate("foo", textcoords=OffsetFrom(l_r, of_xy_ref.copy()), xytext=(10, 0), xy=(0, 0))
+    of_xy_ref[:] = 1
+
+
+@check_figures_equal(extensions=["png"])
+def test_offsetfrom_copies_refcoord_pixels(fig_test, fig_ref):
+    # Same as above, but with unit="pixels" to also exercise the scaling path.
+    ax_t = fig_test.add_subplot()
+    l_t, = ax_t.plot([0, 2], [0, 2])
+    of_xy = np.array([0.25, 0.25])
+    ax_t.annotate("bar", textcoords=OffsetFrom(l_t, of_xy, unit="pixels"),
+                  xytext=(5, -5), xy=(0, 0))
+    of_xy[:] = 2  # Should not affect the annotation.
+
+    ax_r = fig_ref.add_subplot()
+    l_r, = ax_r.plot([0, 2], [0, 2])
+    of_xy_ref = np.array([0.25, 0.25])
+    ax_r.annotate("bar", textcoords=OffsetFrom(l_r, of_xy_ref.copy(), unit="pixels"),
+                  xytext=(5, -5), xy=(0, 0))
+    of_xy_ref[:] = 2
+from matplotlib.transforms import Bbox, Affine2D
+
+
+@check_figures_equal(extensions=["png"])
+def test_offsetfrom_copies_refcoord_bbox(fig_test, fig_ref):
+    # Exercise the BboxBase path in OffsetFrom.__call__ (x = x0 + w*xf, y = y0 + h*yf)
+    # and verify that ref_coord is copied.
+    ax_t = fig_test.add_subplot()
+    # A fixed bbox in display coordinates.
+    bbox = Bbox.from_bounds(10, 20, 100, 60)
+    ref = np.array([0.2, 0.8])
+    # Use xytext=(0,0) to avoid unit scaling effects; we only want the translation from bbox/ref.
+    ax_t.annotate("bbox", xy=(0, 0), xycoords="data",
+                  textcoords=OffsetFrom(bbox, ref, unit="pixels"),
+                  xytext=(0, 0))
+    # Mutate after creation; should have no effect.
+    ref[:] = 1
+
+    ax_r = fig_ref.add_subplot()
+    bbox_r = Bbox.from_bounds(10, 20, 100, 60)
+    ref_r = np.array([0.2, 0.8])
+    ax_r.annotate("bbox", xy=(0, 0), xycoords="data",
+                  textcoords=OffsetFrom(bbox_r, ref_r.copy(), unit="pixels"),
+                  xytext=(0, 0))
+    ref_r[:] = 1
+
+
+@check_figures_equal(extensions=["png"])
+def test_offsetfrom_copies_refcoord_transform(fig_test, fig_ref):
+    # Exercise the Transform path in OffsetFrom.__call__ (x, y = transform(ref_coord)).
+    ax_t = fig_test.add_subplot()
+    ref = np.array([0.25, 0.75])  # Axes coordinates.
+    ax_t.annotate("tr", xy=(0, 0), xycoords="data",
+                  textcoords=OffsetFrom(ax_t.transAxes, ref),
+                  xytext=(0, 0))
+    ref[:] = 0
+
+    ax_r = fig_ref.add_subplot()
+    ref_r = np.array([0.25, 0.75])
+    ax_r.annotate("tr", xy=(0, 0), xycoords="data",
+                  textcoords=OffsetFrom(ax_r.transAxes, ref_r.copy()),
+                  xytext=(0, 0))
+    ref_r[:] = 0
+
+
+@check_figures_equal(extensions=["png"])
+def test_annotate_xytext_defaults_to_xy_and_is_copied(fig_test, fig_ref):
+    # Exercise the branch where xytext defaults to self.xy (xytext=None) and ensure
+    # that later mutation of the input xy array does not affect the text position.
+    ax_t = fig_test.add_subplot()
+    ax_t.set_xlim(0, 1)
+    ax_t.set_ylim(0, 1)
+    xy = np.array([0.2, 0.7])
+    # Do not pass xytext; it defaults to xy.
+    ax_t.annotate("dflt", xy=xy)
+    xy[:] = 0  # Mutate after creation; should not affect.
+
+    ax_r = fig_ref.add_subplot()
+    ax_r.set_xlim(0, 1)
+    ax_r.set_ylim(0, 1)
+    xy_ref = np.array([0.2, 0.7])
+    # Explicitly pass copies to match the default behavior.
+    ax_r.annotate("dflt", xy=xy_ref.copy(), xytext=tuple(xy_ref), textcoords="data")
+    xy_ref[:] = 0
+@check_figures_equal(extensions=["png"])
+def test_offsetfrom_does_not_clamp_out_of_range_bbox(fig_test, fig_ref):
+    # OffsetFrom should support fractional ref_coord values outside [0, 1]
+    # without clamping. Use a fixed bbox in display coordinates and unit="pixels"
+    # so the expected translation is simply x = x0 + w*xf, y = y0 + h*yf.
+    ax_t = fig_test.add_subplot()
+    bbox = Bbox.from_bounds(10, 20, 100, 60)
+    ref = np.array([-0.5, 1.5])
+    ax_t.annotate("unclamped", xy=(0, 0), xycoords="data",
+                  textcoords=OffsetFrom(bbox, ref, unit="pixels"),
+                  xytext=(0, 0))
+
+    ax_r = fig_ref.add_subplot()
+    bbox_r = Bbox.from_bounds(10, 20, 100, 60)
+    ref_r = np.array([-0.5, 1.5])
+    x = bbox_r.x0 + bbox_r.width * ref_r[0]
+    y = bbox_r.y0 + bbox_r.height * ref_r[1]
+    ax_r.annotate("unclamped", xy=(0, 0), xycoords="data",
+                  textcoords=Affine2D().translate(x, y),
+                  xytext=(0, 0))

EOF_114329324912
: '>>>>> Start Test Output'
pytest -rA lib/matplotlib/tests/test_text_copy_inputs.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 3dd06a46750d174f821df5377996f493f1af4ebb lib/matplotlib/tests/test_text_copy_inputs.py
