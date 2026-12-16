#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff 9d22ab09d52d279b125d8770967569de070913b2
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .
git checkout 9d22ab09d52d279b125d8770967569de070913b2 lib/matplotlib/tests/test_clear_deparent.py
git apply -v - <<'EOF_114329324912'
diff --git a/lib/matplotlib/tests/test_clear_deparent.py b/lib/matplotlib/tests/test_clear_deparent.py
new file mode 100644
index 0000000000..81a18102e2
--- /dev/null
+++ b/lib/matplotlib/tests/test_clear_deparent.py
@@ -0,0 +1,110 @@
+import pytest
+import numpy as np
+import matplotlib
+import matplotlib.pyplot as plt
+from matplotlib.patches import Rectangle
+
+
+def test_cla_clears_children_axes_and_fig_original():
+    fig, ax = plt.subplots()
+    lines = ax.plot([], [], [], [])
+    img = ax.imshow([[1]])
+    for art in lines + [img]:
+        assert art.axes is ax
+        assert art.figure is fig
+    ax.clear()
+    for art in lines + [img]:
+        assert art.axes is None
+        assert art.figure is None
+
+
+def test_clf_clears_children_axes_and_fig_various_artists():
+    fig, ax = plt.subplots()
+    # Various artist types
+    line, = ax.plot([0, 1], [1, 0], label="L")
+    sc = ax.scatter([0.2, 0.8], [0.2, 0.8])
+    patch = Rectangle((0.1, 0.1), 0.2, 0.2)
+    ax.add_patch(patch)
+    txt = ax.text(0.5, 0.5, "hi")
+    # Focus on common child artists for figure-level clear.
+    arts = [line, sc, patch, txt]
+    for art in arts:
+        assert art.axes is ax
+        assert art.figure is fig
+
+    # Clear figure should deparent artists from their axes and figure.
+    fig.clf()
+
+    for art in arts:
+        assert art.axes is None
+        assert art.figure is None
+
+
+def test_stateful_plt_cla_only_clears_current_axes():
+    fig, (ax1, ax2) = plt.subplots(1, 2)
+    l1, = ax1.plot([1, 2], [3, 4])
+    l2, = ax2.plot([1, 2], [3, 4])
+
+    assert l1.axes is ax1 and l1.figure is fig
+    assert l2.axes is ax2 and l2.figure is fig
+
+    plt.sca(ax1)
+    plt.cla()  # Clear current axes only.
+
+    assert l1.axes is None and l1.figure is None
+    # Other axes' artist should remain attached.
+    assert l2.axes is ax2 and l2.figure is fig
+
+
+def test_stateful_plt_clf_deparents_artists():
+    fig, ax = plt.subplots()
+    l, = ax.plot([0, 1], [0, 1])
+    im = ax.imshow([[1]])
+
+    assert l.axes is ax and l.figure is fig
+    assert im.axes is ax and im.figure is fig
+
+    # Make fig current and clear figure via pyplot.
+    plt.figure(fig.number)
+    plt.clf()
+
+    assert l.axes is None and l.figure is None
+    assert im.axes is None and im.figure is None
+
+
+def test_readd_artist_after_axes_clear_sets_new_axes_and_figure():
+    fig1, ax1 = plt.subplots()
+    line, = ax1.plot([0, 1], [1, 0])
+    assert line.axes is ax1 and line.figure is fig1
+
+    # Clear and then re-add to a different axes on a different figure.
+    ax1.cla()
+    assert line.axes is None and line.figure is None
+
+    fig2, ax2 = plt.subplots()
+    ax2.add_line(line)
+
+    assert line.axes is ax2 and line.figure is fig2
+
+
+def test_ax_clear_idempotent_and_handles_no_children():
+    # Clearing empty axes should not crash.
+    fig, ax = plt.subplots()
+    ax.clear()
+    ax.clear()  # second time should be fine
+
+    # Clearing with children then clearing again remains deparented and stable.
+    im = ax.imshow([[2]])
+    ax.clear()
+    assert im.axes is None and im.figure is None
+    # Second clear should keep them None and not raise.
+    ax.clear()
+    assert im.axes is None and im.figure is None
+
+
+def test_cla_alias_behaves_like_clear():
+    fig, ax = plt.subplots()
+    l, = ax.plot([1, 2], [3, 4])
+    assert l.axes is ax and l.figure is fig
+    ax.cla()  # alias
+    assert l.axes is None and l.figure is None

EOF_114329324912
: '>>>>> Start Test Output'
pytest -rA lib/matplotlib/tests/test_clear_deparent.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 9d22ab09d52d279b125d8770967569de070913b2 lib/matplotlib/tests/test_clear_deparent.py
