#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff 7fdf772201e4c9bafbc16dfac23b5472d6a53fa2
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .
git checkout 7fdf772201e4c9bafbc16dfac23b5472d6a53fa2 lib/matplotlib/tests/test_cmap_mismatched_names_pr.py
git apply -v - <<'EOF_114329324912'
diff --git a/lib/matplotlib/tests/test_cmap_mismatched_names_pr.py b/lib/matplotlib/tests/test_cmap_mismatched_names_pr.py
new file mode 100644
index 0000000000..8cbe62f459
--- /dev/null
+++ b/lib/matplotlib/tests/test_cmap_mismatched_names_pr.py
@@ -0,0 +1,104 @@
+import numpy as np
+import pytest
+
+import matplotlib
+import matplotlib.pyplot as plt
+import matplotlib.colors as mcolors
+
+
+def test_set_cmap_mismatched_name_pyplot_imshow_ok():
+    # Create a modified builtin colormap and then give it a mismatched internal name
+    cmap = matplotlib.colormaps["viridis"].with_extremes(over='r')
+    old_internal_name = "internal-viridis-like"
+    cmap.name = old_internal_name
+
+    reg_name = "registered-viridis-like"
+    try:
+        # Register under a different name. The registry should update the cmap.name to reg_name.
+        matplotlib.colormaps.register(name=reg_name, cmap=cmap)
+
+        # The original object should not be mutated by registration
+        assert cmap.name == old_internal_name
+
+        # Using pyplot's default colormap mechanism should work without raising,
+        # even though the original object's name was different.
+        plt.set_cmap(reg_name)
+        fig, ax = plt.subplots()
+        im = ax.imshow(np.array([[1, 2], [3, 4]]))  # Should not raise
+
+        # Ensure the image picked up the colormap we registered
+        returned = im.get_cmap()
+        # Equality should ignore name differences
+        assert returned == cmap
+        # The colormap returned by pyplot should have the registered name
+        assert returned.name == reg_name
+    finally:
+        # Clean up registration
+        try:
+            matplotlib.colormaps.unregister(reg_name)
+        except Exception:
+            pass
+
+
+def test_register_custom_colormap_mismatched_name_registry_and_lookup():
+    # Create a custom colormap with an internal name that differs from the one we'll register
+    colors = [(0.0, 0.0, 0.0), (0.8, 0.2, 0.1), (1.0, 1.0, 1.0)]
+    internal_name = "some_cmap_name_internal"
+    cmap = mcolors.LinearSegmentedColormap.from_list(internal_name, colors)
+
+    reg_name = "my_cmap_name_registered"
+    try:
+        matplotlib.colormaps.register(name=reg_name, cmap=cmap)
+
+        # The original object's name should remain unchanged by registration
+        assert cmap.name == internal_name
+
+        # The registry should store a copy whose .name is updated to reg_name
+        reg_cmap = matplotlib.colormaps[reg_name]
+        assert reg_cmap.name == reg_name
+
+        # Looking up by the registered name via pyplot should return it and be equal to the original cmap
+        got = plt.get_cmap(reg_name)
+        assert got == cmap
+        assert got.name == reg_name
+
+        # Ensure using the colormap via pyplot default works without error
+        plt.set_cmap(reg_name)
+        fig, ax = plt.subplots()
+        im = ax.imshow(np.array([[0, 1], [2, 3]]))  # Should not raise
+        assert im.get_cmap() == reg_cmap
+
+        # The old internal name should not be a valid lookup anymore
+        with pytest.raises((KeyError, ValueError)):
+            _ = matplotlib.colormaps[internal_name]
+        with pytest.raises(ValueError):
+            matplotlib.colormaps.get_cmap(internal_name)
+    finally:
+        try:
+            matplotlib.colormaps.unregister(reg_name)
+        except Exception:
+            pass
+
+
+def test_mismatched_name_with_rcparams_default():
+    # If the rcParams default is set to the registered name, imshow should work and use it.
+    cmap = matplotlib.colormaps["plasma"].with_extremes(under='k')
+    cmap.name = "plasma-altered-internal"
+    reg_name = "plasma-altered-registered"
+    try:
+        matplotlib.colormaps.register(name=reg_name, cmap=cmap)
+
+        # Original colormap object should not have its internal name mutated by registration
+        assert cmap.name == "plasma-altered-internal"
+
+        with matplotlib.rc_context(rc={'image.cmap': reg_name}):
+            fig, ax = plt.subplots()
+            im = ax.imshow(np.arange(9).reshape(3, 3))  # Should not raise
+            # The image's colormap should be the registered one
+            assert im.get_cmap().name == reg_name
+            assert im.get_cmap() == cmap
+    finally:
+        try:
+            matplotlib.colormaps.unregister(reg_name)
+        except Exception:
+            pass

EOF_114329324912
: '>>>>> Start Test Output'
pytest -rA lib/matplotlib/tests/test_cmap_mismatched_names_pr.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 7fdf772201e4c9bafbc16dfac23b5472d6a53fa2 lib/matplotlib/tests/test_cmap_mismatched_names_pr.py
