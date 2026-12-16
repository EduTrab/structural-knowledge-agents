#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff 1c8668b0a021832386470ddf740d834e02c66f69
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -v --no-use-pep517 --no-build-isolation -e .
git checkout 1c8668b0a021832386470ddf740d834e02c66f69 sklearn/mixture/tests/test_fit_predict_consistency_extra.py
git apply -v - <<'EOF_114329324912'
diff --git a/sklearn/mixture/tests/test_fit_predict_consistency_extra.py b/sklearn/mixture/tests/test_fit_predict_consistency_extra.py
new file mode 100644
index 000000000..3c8d1e3b2
--- /dev/null
+++ b/sklearn/mixture/tests/test_fit_predict_consistency_extra.py
@@ -0,0 +1,105 @@
+import numpy as np
+from numpy.testing import assert_array_equal
+import pytest
+
+from sklearn.mixture import GaussianMixture, BayesianGaussianMixture
+
+COV_TYPES = ["full", "tied", "diag", "spherical"]
+
+
+def _random_data(seed=0, n_samples=500, n_features=4):
+    rng = np.random.RandomState(seed)
+    return rng.randn(n_samples, n_features)
+
+
+@pytest.mark.parametrize("covariance_type", COV_TYPES)
+def test_gaussian_mixture_fit_predict_n_init_cov_types(covariance_type):
+    # Check that fit_predict is equivalent to predict after fit when n_init > 1
+    X = _random_data(seed=0, n_samples=800, n_features=5)
+    gm = GaussianMixture(
+        n_components=5, n_init=7, random_state=0, covariance_type=covariance_type
+    )
+    y_pred1 = gm.fit_predict(X)
+    y_pred2 = gm.predict(X)
+    assert_array_equal(y_pred1, y_pred2)
+
+
+@pytest.mark.parametrize("init_params", ["kmeans", "random"])
+def test_gaussian_mixture_fit_predict_n_init_init_params(init_params):
+    # Check consistency across different initializations
+    X = _random_data(seed=1, n_samples=600, n_features=6)
+    gm = GaussianMixture(
+        n_components=6, n_init=5, random_state=0, init_params=init_params
+    )
+    y_pred1 = gm.fit_predict(X)
+    y_pred2 = gm.predict(X)
+    assert_array_equal(y_pred1, y_pred2)
+
+
+def test_gaussian_mixture_fit_predict_n_init_no_random_state():
+    # Even without a fixed random_state, predictions must be consistent
+    X = _random_data(seed=2, n_samples=700, n_features=3)
+    gm = GaussianMixture(n_components=4, n_init=8)  # random_state=None
+    y_pred1 = gm.fit_predict(X)
+    y_pred2 = gm.predict(X)
+    assert_array_equal(y_pred1, y_pred2)
+
+
+def test_gaussian_mixture_fit_predict_n_init_low_iter_high_tol():
+    # With very few iterations and high tol (likely early stopping),
+    # fit_predict must still match predict due to final E-step.
+    X = _random_data(seed=3, n_samples=500, n_features=5)
+    gm = GaussianMixture(
+        n_components=5, n_init=10, max_iter=1, tol=1e9, random_state=0
+    )
+    y_pred1 = gm.fit_predict(X)
+    y_pred2 = gm.predict(X)
+    assert_array_equal(y_pred1, y_pred2)
+
+
+@pytest.mark.parametrize("covariance_type", COV_TYPES)
+def test_bayesian_gaussian_mixture_fit_predict_n_init_cov_types(covariance_type):
+    # BayesianGMM also relies on BaseMixture.fit_predict behavior
+    X = _random_data(seed=4, n_samples=900, n_features=4)
+    bgm = BayesianGaussianMixture(
+        n_components=5, n_init=6, random_state=0, covariance_type=covariance_type
+    )
+    y_pred1 = bgm.fit_predict(X)
+    y_pred2 = bgm.predict(X)
+    assert_array_equal(y_pred1, y_pred2)
+
+
+@pytest.mark.parametrize("prior_type", ["dirichlet_process", "dirichlet_distribution"])
+def test_bayesian_gaussian_mixture_fit_predict_n_init_prior_types(prior_type):
+    X = _random_data(seed=5, n_samples=600, n_features=5)
+    bgm = BayesianGaussianMixture(
+        n_components=6,
+        n_init=5,
+        random_state=0,
+        weight_concentration_prior_type=prior_type,
+        covariance_type="diag",
+    )
+    y_pred1 = bgm.fit_predict(X)
+    y_pred2 = bgm.predict(X)
+    assert_array_equal(y_pred1, y_pred2)
+
+
+def test_bayesian_gaussian_mixture_fit_predict_low_iter_high_tol():
+    X = _random_data(seed=6, n_samples=500, n_features=4)
+    bgm = BayesianGaussianMixture(
+        n_components=4, n_init=7, max_iter=1, tol=1e9, random_state=0
+    )
+    y_pred1 = bgm.fit_predict(X)
+    y_pred2 = bgm.predict(X)
+    assert_array_equal(y_pred1, y_pred2)
+def test_gaussian_mixture_predict_on_permuted_X_matches_permuted_labels():
+    # After fit_predict, calling predict on a permuted X should return the
+    # labels in the same permuted order. A buggy implementation that reuses
+    # cached responsibilities from fit_predict would fail this test.
+    X = _random_data(seed=7, n_samples=600, n_features=4)
+    gm = GaussianMixture(n_components=4, n_init=5, random_state=0)
+    y_fit = gm.fit_predict(X)
+    # Permute X by reversing the order
+    y_pred_on_permuted = gm.predict(X[::-1])
+    # Predictions must be the reversed labels of the original X
+    assert_array_equal(y_pred_on_permuted, y_fit[::-1])

EOF_114329324912
: '>>>>> Start Test Output'
pytest -rA sklearn/mixture/tests/test_fit_predict_consistency_extra.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 1c8668b0a021832386470ddf740d834e02c66f69 sklearn/mixture/tests/test_fit_predict_consistency_extra.py
