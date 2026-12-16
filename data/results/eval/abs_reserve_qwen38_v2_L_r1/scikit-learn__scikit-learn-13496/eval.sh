#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff 3aefc834dce72e850bff48689bea3c7dff5f3fad
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -v --no-use-pep517 --no-build-isolation -e .
git checkout 3aefc834dce72e850bff48689bea3c7dff5f3fad sklearn/ensemble/tests/test_iforest_warm_start_extended.py
git apply -v - <<'EOF_114329324912'
diff --git a/sklearn/ensemble/tests/test_iforest_warm_start_extended.py b/sklearn/ensemble/tests/test_iforest_warm_start_extended.py
new file mode 100644
index 000000000..071271d71
--- /dev/null
+++ b/sklearn/ensemble/tests/test_iforest_warm_start_extended.py
@@ -0,0 +1,175 @@
+import numpy as np
+import pytest
+from scipy.sparse import csc_matrix, csr_matrix
+
+from sklearn.ensemble import IsolationForest
+from sklearn.utils import check_random_state
+
+# Silence expected warnings to focus on behavior under test
+pytestmark = [
+    pytest.mark.filterwarnings('ignore:default contamination'),
+    pytest.mark.filterwarnings('ignore:behaviour="old"'),
+]
+
+def _make_data(n_samples=40, n_features=3, seed=0):
+    rng = check_random_state(seed)
+    X = rng.randn(n_samples, n_features)
+    X_test = rng.randn(n_samples // 2, n_features)
+    return rng, X, X_test
+
+def test_warm_start_increase_multiple():
+    rng, X, _ = _make_data(seed=0)
+    # fit first batch of trees
+    clf = IsolationForest(n_estimators=5, max_samples=X.shape[0],
+                          random_state=rng, warm_start=True)
+    clf.fit(X)
+    first_tree = clf.estimators_[0]
+    # add more trees incrementally
+    clf.set_params(n_estimators=8)
+    clf.fit(X)
+    clf.set_params(n_estimators=10)
+    clf.fit(X)
+    assert len(clf.estimators_) == 10
+    # ensure no overwrite of existing trees (avoid ordering assumptions)
+    assert any(est is first_tree for est in clf.estimators_)
+
+def test_warm_start_no_increase_warns_and_no_change():
+    rng, X, _ = _make_data(seed=1)
+    clf = IsolationForest(n_estimators=6, max_samples=X.shape[0],
+                          random_state=rng, warm_start=True)
+    clf.fit(X)
+    before_estimators = list(clf.estimators_)
+    # fitting again with same n_estimators should warn and not change estimators
+    with pytest.warns(UserWarning):
+        clf.fit(X)
+    assert len(clf.estimators_) == len(before_estimators)
+    # content unchanged without enforcing order
+    assert set(id(e) for e in clf.estimators_) == set(id(e) for e in before_estimators)
+
+def test_warm_start_decrease_raises_value_error():
+    rng, X, _ = _make_data(seed=2)
+    clf = IsolationForest(n_estimators=7, max_samples=X.shape[0],
+                          random_state=rng, warm_start=True)
+    clf.fit(X)
+    # decreasing n_estimators should raise ValueError under warm_start
+    clf.set_params(n_estimators=3)
+    with pytest.raises(ValueError):
+        clf.fit(X)
+
+def test_toggle_warm_start_after_initial_fit_preserves_estimators():
+    rng, X, _ = _make_data(seed=3)
+    # initial fit without warm_start
+    clf = IsolationForest(n_estimators=4, max_samples=X.shape[0],
+                          random_state=rng, warm_start=False)
+    clf.fit(X)
+    first_tree = clf.estimators_[0]
+    # toggle warm_start and increase n_estimators -> should add new trees
+    clf.set_params(warm_start=True, n_estimators=6)
+    clf.fit(X)
+    assert len(clf.estimators_) == 6
+    assert any(est is first_tree for est in clf.estimators_)
+
+def test_no_warm_start_refit_overwrites_estimators():
+    rng, X, _ = _make_data(seed=4)
+    clf = IsolationForest(n_estimators=4, max_samples=X.shape[0],
+                          random_state=rng, warm_start=False)
+    clf.fit(X)
+    first_tree = clf.estimators_[0]
+    # Refitting with same params and warm_start=False should rebuild forest
+    clf.fit(X)
+    assert len(clf.estimators_) == 4
+    assert not any(est is first_tree for est in clf.estimators_)
+
+def test_get_params_contains_warm_start_and_default_false():
+    clf_default = IsolationForest()
+    params = clf_default.get_params()
+    assert 'warm_start' in params
+    assert params['warm_start'] is False
+    clf_true = IsolationForest(warm_start=True)
+    assert clf_true.get_params()['warm_start'] is True
+
+def test_warm_start_bootstrap_true_and_false():
+    rng, X, _ = _make_data(seed=5)
+    for bootstrap in [True, False]:
+        clf = IsolationForest(n_estimators=3, max_samples=X.shape[0],
+                              bootstrap=bootstrap, random_state=rng, warm_start=True)
+        clf.fit(X)
+        clf.set_params(n_estimators=5)
+        clf.fit(X)
+        assert len(clf.estimators_) == 5
+
+def test_warm_start_sparse_vs_dense_consistency():
+    rng, X, X_test = _make_data(seed=6)
+    for sparse_format in [csc_matrix, csr_matrix]:
+        X_sparse = sparse_format(X)
+        X_test_sparse = sparse_format(X_test)
+
+        # Dense warm-start
+        clf_dense = IsolationForest(n_estimators=3, random_state=1,
+                                    warm_start=True).fit(X)
+        clf_dense.set_params(n_estimators=6)
+        clf_dense.fit(X)
+        dense_pred = clf_dense.predict(X_test)
+
+        # Sparse warm-start with identical random_state and sequence
+        clf_sparse = IsolationForest(n_estimators=3, random_state=1,
+                                     warm_start=True).fit(X_sparse)
+        clf_sparse.set_params(n_estimators=6)
+        clf_sparse.fit(X_sparse)
+        sparse_pred = clf_sparse.predict(X_test_sparse)
+
+        np.testing.assert_array_equal(dense_pred, sparse_pred)
+
+def test_setting_warm_start_attribute_post_init():
+    rng, X, _ = _make_data(seed=7)
+    clf = IsolationForest(n_estimators=3, max_samples=X.shape[0],
+                          random_state=rng)
+    clf.fit(X)
+    first_tree = clf.estimators_[0]
+    # Set attribute directly and add one more estimator
+    clf.warm_start = True
+    clf.set_params(n_estimators=4)
+    clf.fit(X)
+    assert len(clf.estimators_) == 4
+    assert any(est is first_tree for est in clf.estimators_)
+
+def test_warm_start_score_samples_shape():
+    rng, X, _ = _make_data(seed=8)
+    clf = IsolationForest(n_estimators=2, max_samples=X.shape[0],
+                          random_state=rng, warm_start=True)
+    clf.fit(X)
+    clf.set_params(n_estimators=5)
+    clf.fit(X)
+    scores = clf.score_samples(X)
+    assert scores.shape == (X.shape[0],)
+def test_warm_start_vs_single_fit_identical_seeds_and_predictions():
+    # With proper RNG advancement, warm-starting in steps should yield the same
+    # estimator seeds and predictions as fitting once with the final n_estimators.
+    rng, X, X_test = _make_data(seed=9)
+    n1, n2 = 5, 9
+
+    clf_ws = IsolationForest(
+        n_estimators=n1,
+        max_samples=X.shape[0],
+        random_state=0,
+        warm_start=True,
+    )
+    clf_ws.fit(X)
+    clf_ws.set_params(n_estimators=n2)
+    clf_ws.fit(X)
+
+    clf_single = IsolationForest(
+        n_estimators=n2,
+        max_samples=X.shape[0],
+        random_state=0,
+        warm_start=False,
+    ).fit(X)
+
+    # Compare estimator seeds (should be identical sequence)
+    seeds_ws = [est.random_state for est in clf_ws.estimators_]
+    seeds_single = [est.random_state for est in clf_single.estimators_]
+    assert seeds_ws == seeds_single
+
+    # And predictions / scores should match exactly
+    np.testing.assert_array_equal(clf_ws.predict(X_test), clf_single.predict(X_test))
+    np.testing.assert_allclose(clf_ws.score_samples(X_test), clf_single.score_samples(X_test))

EOF_114329324912
: '>>>>> Start Test Output'
pytest -rA sklearn/ensemble/tests/test_iforest_warm_start_extended.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 3aefc834dce72e850bff48689bea3c7dff5f3fad sklearn/ensemble/tests/test_iforest_warm_start_extended.py
