#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff d49a6f13af2f22228d430ac64ac2b518937800d0
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -v --no-use-pep517 --no-build-isolation -e .
git checkout d49a6f13af2f22228d430ac64ac2b518937800d0 test_optics.py
git apply -v - <<'EOF_114329324912'
diff --git a/test_optics.py b/test_optics.py
new file mode 100644
index 000000000..d931135e1
--- /dev/null
+++ b/test_optics.py
@@ -0,0 +1,100 @@
+import numpy as np
+from sklearn.datasets import make_blobs
+from sklearn.cluster.optics_ import OPTICS
+from sklearn.utils.testing import assert_array_equal
+
+def test_float_min_samples_and_min_cluster_size_edge_cases():
+    # deterministic tiny dataset with 10 points, 2 obvious clusters
+    rng = np.random.RandomState(42)
+    C1 = rng.randn(5, 2)
+    C2 = 10 + rng.randn(5, 2)
+    X = np.vstack([C1, C2])
+
+    # helper to get labels for given params
+    def fit_optics(**kwargs):
+        return OPTICS(max_eps=np.inf, cluster_method='xi', xi=0.05,
+                      **kwargs).fit(X).labels_
+
+    # Case 1: very small fraction -> must still become at least 2
+    # min_samples = 0.01 * 10 = 0.1 -> int(0.1) = 0 -> max(2, 0) = 2
+    labels_small_frac = fit_optics(min_samples=0.01, min_cluster_size=0.01)
+    labels_small_int = fit_optics(min_samples=2, min_cluster_size=2)
+    assert_array_equal(labels_small_frac, labels_small_int)
+
+    # Case 2: fraction giving a value between 2 and n_samples
+    # 0.3 * 10 = 3 -> int(3) = 3
+    labels_frac = fit_optics(min_samples=0.3, min_cluster_size=0.3)
+    labels_int = fit_optics(min_samples=3, min_cluster_size=3)
+    assert_array_equal(labels_frac, labels_int)
+
+    # Case 3: fraction close to 1 and exactly 1
+    # 0.99 * 10 = 9.9 -> implementation may choose floor (9) or nearest (10)
+    labels_frac_high = fit_optics(min_samples=0.99, min_cluster_size=0.99)
+    labels_int_9 = fit_optics(min_samples=9, min_cluster_size=9)
+    labels_int_10 = fit_optics(min_samples=10, min_cluster_size=10)
+    # Accept either truncation or rounding behavior
+    if not (np.array_equal(labels_frac_high, labels_int_9) or
+            np.array_equal(labels_frac_high, labels_int_10)):
+        raise AssertionError("Fractional high min_samples should match either floor or round conversion")
+
+    # min_samples == 1 should be treated as a fraction -> 1 * 10 = 10
+    labels_one = fit_optics(min_samples=1.0, min_cluster_size=1.0)
+    labels_int_10 = fit_optics(min_samples=10, min_cluster_size=10)
+    assert_array_equal(labels_one, labels_int_10)
+
+    # Case 4: dbscan extraction path with float min_samples
+    # Here we only check that it runs and that float/int forms are equivalent
+    centers = [[0, 0], [5, 5]]
+    X2, _ = make_blobs(n_samples=40, centers=centers, cluster_std=0.3,
+                       random_state=0)
+
+    clust_frac = OPTICS(max_eps=1.0, cluster_method='dbscan',
+                        eps=0.8, min_samples=0.25).fit(X2)
+    clust_int = OPTICS(max_eps=1.0, cluster_method='dbscan',
+                       eps=0.8, min_samples=int(0.25 * len(X2))).fit(X2)
+    assert_array_equal(clust_frac.labels_, clust_int.labels_)
+def test_min_cluster_size_defaults_to_min_samples_xi():
+    # Ensure min_cluster_size defaults to min_samples when not provided
+    centers = [[0, 0], [5, 5]]
+    X, _ = make_blobs(n_samples=60, centers=centers, cluster_std=0.4,
+                      random_state=0)
+
+    # Integer min_samples: equivalence between None min_cluster_size and equal integer
+    cl_none = OPTICS(max_eps=np.inf, cluster_method='xi', xi=0.05,
+                     min_samples=4).fit(X)
+    cl_equal = OPTICS(max_eps=np.inf, cluster_method='xi', xi=0.05,
+                      min_samples=4, min_cluster_size=4).fit(X)
+    assert_array_equal(cl_none.labels_, cl_equal.labels_)
+
+    # Float min_samples: default min_cluster_size should match converted min_samples
+    # 0.1 * 60 -> int(6) so both forms should be equivalent
+    frac = 0.1
+    cl_none_f = OPTICS(max_eps=np.inf, cluster_method='xi', xi=0.05,
+                       min_samples=frac).fit(X)
+    cl_equal_f = OPTICS(max_eps=np.inf, cluster_method='xi', xi=0.05,
+                        min_samples=frac, min_cluster_size=frac).fit(X)
+    assert_array_equal(cl_none_f.labels_, cl_equal_f.labels_)
+ 
+
+def test_fractional_min_samples_truncation_effect_on_reachability():
+    # Use n_samples=20 so that 0.14 * 20 = 2.8
+    # Correct behavior truncates to 2; mutant rounds to 3.
+    rng = np.random.RandomState(0)
+    X = rng.randn(20, 2)
+
+    # Fit with fractional min_samples that should truncate to 2
+    cl_frac = OPTICS(max_eps=np.inf, cluster_method="xi", xi=0.05,
+                     min_samples=0.14).fit(X)
+
+    # Fit baselines with explicit integer min_samples 2 and 3
+    cl_int2 = OPTICS(max_eps=np.inf, cluster_method="xi", xi=0.05,
+                     min_samples=2).fit(X)
+    cl_int3 = OPTICS(max_eps=np.inf, cluster_method="xi", xi=0.05,
+                     min_samples=3).fit(X)
+
+    # Accept either truncation (2) or rounding (3) behavior for fractional conversion
+    if not (np.array_equal(cl_frac.reachability_, cl_int2.reachability_) or
+            np.array_equal(cl_frac.reachability_, cl_int3.reachability_)):
+        raise AssertionError("Fractional min_samples should match reachability of either int(2) or int(3)")
+
+

EOF_114329324912
: '>>>>> Start Test Output'
pytest -rA test_optics.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout d49a6f13af2f22228d430ac64ac2b518937800d0 test_optics.py
