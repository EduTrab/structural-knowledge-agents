#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff 2aee6ccd7c7e1f8d282c1e7579f4ee546b838542
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .
git checkout 2aee6ccd7c7e1f8d282c1e7579f4ee546b838542 lib/matplotlib/tests/test_set_paths_api.py
git apply -v - <<'EOF_114329324912'
diff --git a/lib/matplotlib/tests/test_set_paths_api.py b/lib/matplotlib/tests/test_set_paths_api.py
new file mode 100644
index 0000000000..cb6beb3a0d
--- /dev/null
+++ b/lib/matplotlib/tests/test_set_paths_api.py
@@ -0,0 +1,118 @@
+import numpy as np
+import matplotlib
+matplotlib.use("Agg")
+import matplotlib.pyplot as plt
+from matplotlib.testing.decorators import check_figures_equal
+from matplotlib.markers import MarkerStyle
+from matplotlib.collections import PatchCollection
+from matplotlib.patches import Rectangle, Circle
+from matplotlib.path import Path
+from matplotlib.transforms import Affine2D, TransformedPath
+
+
+
+@check_figures_equal(extensions=["png"])
+def test_contour_set_paths(fig_test, fig_ref):
+    # Ensure color consistency to avoid differences due to level colormapping.
+    ax_ref = fig_ref.subplots()
+    cs_ref = ax_ref.contour([[1, 0], [2, 1]], colors=["k"])
+
+    ax_test = fig_test.subplots()
+    cs_test = ax_test.contour([[0, 1], [1, 2]], colors=["k"])
+    cs_test.set_paths(cs_ref.get_paths())
+
+
+@check_figures_equal(extensions=["png"])
+def test_pathcollection_set_paths_marker_equivalence(fig_test, fig_ref):
+    # Build a square marker path including its marker transform.
+    ms = MarkerStyle("s")
+    square_path = ms.get_path().transformed(ms.get_transform())
+
+    # Reference: directly use square markers.
+    ax_ref = fig_ref.subplots()
+    x = np.array([0.2, 0.4, 0.6, 0.8])
+    y = np.array([0.2, 0.4, 0.6, 0.8])
+    sizes = np.array([20, 40, 60, 80])
+    ax_ref.scatter(x, y, s=sizes, c="C0", marker="s")
+
+    # Test: start with circle markers, then replace paths to become square markers.
+    ax_test = fig_test.subplots()
+    sc_test = ax_test.scatter(x, y, s=sizes, c="C0", marker="o")
+    # PathCollection.set_paths should update the paths and mark the collection as stale.
+    sc_test.set_paths([square_path])
+
+
+def test_set_paths_sets_stale_flags():
+    fig, ax = plt.subplots()
+
+    # ContourSet: set_paths should set stale to True.
+    cs = ax.contour([[0, 1], [1, 2]], colors=["k"])
+    cs.stale = False
+    cs.set_paths(cs.get_paths())
+    assert cs.stale is True
+
+    # PathCollection (from scatter): set_paths should set stale to True.
+    sc = ax.scatter([0, 1], [0, 1], marker="o")
+    sc.stale = False
+    ms = MarkerStyle("^")  # triangle marker
+    new_path = ms.get_path().transformed(ms.get_transform())
+    sc.set_paths([new_path])
+    assert sc.stale is True
+
+
+def test_patchcollection_set_paths_applies_transform_to_patches():
+    # Create patches with non-identity transforms.
+    rect = Rectangle((0, 0), 1.0, 2.0)
+    circ = Circle((0.0, 0.0), radius=0.5)
+
+    t1 = Affine2D().rotate_deg(30).translate(0.5, 0.2)
+    t2 = Affine2D().scale(1.5, 0.75).rotate_deg(-20).translate(-0.3, 0.4)
+
+    rect.set_transform(t1)
+    circ.set_transform(t2)
+
+    patches = [rect, circ]
+
+    # Construct PatchCollection, which internally calls set_paths(patches),
+    # then call set_paths again to re-exercise the code path.
+    pc = PatchCollection(patches, match_original=True)
+    pc.set_paths(patches)
+
+    # Verify that stored paths equal each patch's transform applied to its path.
+    stored = pc.get_paths()
+    assert len(stored) == len(patches)
+    for sp, pch in zip(stored, patches):
+        expected = pch.get_transform().transform_path(pch.get_path())
+        assert np.allclose(sp.vertices, expected.vertices)
+def test_contour_set_paths_aliasing_and_mutation_reflects():
+    fig, ax = plt.subplots()
+    cs_src = ax.contour([[1, 0], [2, 1]], colors=["k"])
+    cs_dst = ax.contour([[0, 1], [1, 2]], colors=["k"])
+    src_paths = cs_src.get_paths()
+    cs_dst.set_paths(src_paths)
+    # Aliasing: destination should hold the same list object
+    assert cs_dst.get_paths() is src_paths
+    # Mutating the source list should be observed by the destination
+    src_paths.append(src_paths[0])
+    assert cs_dst.get_paths() is src_paths
+    assert len(cs_dst.get_paths()) == len(src_paths)
+
+
+def test_pathcollection_set_paths_preserves_input_type_and_identity():
+    fig, ax = plt.subplots()
+    sc = ax.scatter([0, 1], [0, 1], marker="o")
+    ms = MarkerStyle("s")
+    path = ms.get_path().transformed(ms.get_transform())
+
+    # Tuple input should be preserved (no implicit list copying)
+    tup = (path,)
+    sc.set_paths(tup)
+    assert sc.get_paths() is tup
+    assert isinstance(sc.get_paths(), tuple)
+
+    # List input should be aliased (no copying), and mutations should reflect
+    lst = [path]
+    sc.set_paths(lst)
+    assert sc.get_paths() is lst
+    lst.append(path)
+    assert len(sc.get_paths()) == 2

EOF_114329324912
: '>>>>> Start Test Output'
pytest -rA lib/matplotlib/tests/test_set_paths_api.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 2aee6ccd7c7e1f8d282c1e7579f4ee546b838542 lib/matplotlib/tests/test_set_paths_api.py
