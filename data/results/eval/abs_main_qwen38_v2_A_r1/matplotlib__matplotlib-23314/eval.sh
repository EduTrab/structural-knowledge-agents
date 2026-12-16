#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff 97fc1154992f64cfb2f86321155a7404efeb2d8a
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .
git checkout 97fc1154992f64cfb2f86321155a7404efeb2d8a lib/mpl_toolkits/tests/test_invisible_axes_visibility.py
git apply -v - <<'EOF_114329324912'
diff --git a/lib/mpl_toolkits/tests/test_invisible_axes_visibility.py b/lib/mpl_toolkits/tests/test_invisible_axes_visibility.py
new file mode 100644
index 0000000000..649c60468b
--- /dev/null
+++ b/lib/mpl_toolkits/tests/test_invisible_axes_visibility.py
@@ -0,0 +1,104 @@
+
+import pytest
+import matplotlib.pyplot as plt
+from matplotlib.testing.decorators import check_figures_equal
+
+def _add_demo_content(ax, three_d=False):
+    if three_d:
+        ax.scatter([1, 2], [1, 0], [0, 1], c=['r', 'b'])
+        ax.set_title("3D scatter")
+        ax.set_xlabel("X"); ax.set_ylabel("Y"); ax.set_zlabel("Z")
+    else:
+        ax.plot([0, 1], [1, 0])
+        ax.set_title("2D line")
+        ax.set_xlabel("X"); ax.set_ylabel("Y")
+
+@check_figures_equal(extensions=["png"])
+def test_invisible_axes_2d_equals_empty(fig_test, fig_ref):
+    ax = fig_test.subplots()
+    _add_demo_content(ax, three_d=False)
+    ax.set_visible(False)
+    # Reference: empty figure
+    fig_ref.subplots()
+    fig_ref.clf()
+
+@check_figures_equal(extensions=["png"])
+def test_invisible_axes_3d_equals_empty(fig_test, fig_ref):
+    ax3d = fig_test.subplots(subplot_kw=dict(projection='3d'))
+    _add_demo_content(ax3d, three_d=True)
+    ax3d.set_visible(False)
+    # Reference: empty figure
+    fig_ref.subplots()
+    fig_ref.clf()
+
+@check_figures_equal(extensions=["png"])
+def test_mixed_2d_visible_3d_invisible_equals_2d_visible_2d_invisible(fig_test, fig_ref):
+    # Test: left 2D visible, right 3D invisible
+    ax2d_t, ax_right_placeholder = fig_test.subplots(1, 2)
+    _add_demo_content(ax2d_t, three_d=False)
+    ax_right_placeholder.remove()
+    ax3d_t = fig_test.add_subplot(1, 2, 2, projection='3d')
+    _add_demo_content(ax3d_t, three_d=True)
+    ax3d_t.set_visible(False)
+
+    # Reference: left 2D visible, right 2D invisible
+    ax2d_r, ax2d_invis_r = fig_ref.subplots(1, 2)
+    _add_demo_content(ax2d_r, three_d=False)
+    _add_demo_content(ax2d_invis_r, three_d=False)
+    ax2d_invis_r.set_visible(False)
+
+@check_figures_equal(extensions=["png"])
+def test_3d_visibility_toggle_then_invisible(fig_test, fig_ref):
+    # Toggle 3D visibility and end invisible: should render as empty
+    ax3d = fig_test.add_subplot(1, 1, 1, projection='3d')
+    _add_demo_content(ax3d, three_d=True)
+    ax3d.set_visible(True)
+    _add_demo_content(ax3d, three_d=True)
+    ax3d.set_visible(False)
+
+    # Reference: 2D invisible axes (known to not draw)
+    ax2d = fig_ref.subplots()
+    _add_demo_content(ax2d, three_d=False)
+    ax2d.set_visible(False)
+
+def test_invisible_axes_events_3d():
+    # Invisible 3D axes should not respond to events
+    fig = plt.figure()
+    ax = fig.add_subplot(1, 1, 1, projection='3d')
+    fig.canvas.draw()
+    w, h = fig.canvas.get_width_height()
+    assert fig.canvas.inaxes((w // 2, h // 2)) is ax
+    ax.set_visible(False)
+    fig.canvas.draw()
+    assert fig.canvas.inaxes((w // 2, h // 2)) is None
+def test_invisible_3d_does_not_unstale_viewlim():
+    # When a 3D axes is invisible, its draw() should not call _unstale_viewLim()
+    fig = plt.figure()
+    ax = fig.add_subplot(1, 1, 1, projection='3d')
+
+    called = []
+    def fake_unstale_viewLim(self):
+        called.append(True)
+
+    # Monkeypatch the method on this specific axes instance
+    ax._unstale_viewLim = fake_unstale_viewLim.__get__(ax, type(ax))
+
+    ax.set_visible(False)
+    fig.canvas.draw()
+
+    assert not called, "Axes3D.draw() should not call _unstale_viewLim when the axes are invisible"
+def test_3d_visibility_toggle_preserves_axis_state():
+    # Toggling visibility off and back on should not change axis-on state
+    fig = plt.figure()
+    ax = fig.add_subplot(1, 1, 1, projection='3d')
+    # Default axis state should be on
+    assert getattr(ax, "_axis3don", True) is True
+    fig.canvas.draw()
+    # Make invisible and draw; mutated code will set _axis3don = False here
+    ax.set_visible(False)
+    fig.canvas.draw()
+    # Toggle back to visible and draw
+    ax.set_visible(True)
+    fig.canvas.draw()
+    # Axis-on state should still be True; mutated patch incorrectly changes it
+    assert ax._axis3don is True

EOF_114329324912
: '>>>>> Start Test Output'
pytest -rA lib/mpl_toolkits/tests/test_invisible_axes_visibility.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 97fc1154992f64cfb2f86321155a7404efeb2d8a lib/mpl_toolkits/tests/test_invisible_axes_visibility.py
