#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff b9179e80d2daa1bb6cba1ffe35ca9e6612e115c9
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .
git checkout b9179e80d2daa1bb6cba1ffe35ca9e6612e115c9 sympy/polys/tests/test_factor_extension.py
git apply -v - <<'EOF_114329324912'
diff --git a/sympy/polys/tests/test_factor_extension.py b/sympy/polys/tests/test_factor_extension.py
new file mode 100644
index 0000000000..011f987011
--- /dev/null
+++ b/sympy/polys/tests/test_factor_extension.py
@@ -0,0 +1,83 @@
+
+import sympy as sp
+from sympy.abc import x, y, z, t
+I = sp.I
+
+def test_issue_5786_regression():
+    expr = (x - I*y)*(z - I*t)
+    expanded = sp.expand(expr)
+    factored = sp.factor(expanded, extension=[I])
+    assert sp.expand(factored) == expanded
+
+def test_factor_does_not_drop_linear_factor_with_extension_I():
+    expr = (x - 1)*(y - 1)
+    expanded = sp.expand(expr)
+    factored = sp.factor(expanded, extension=[I])
+    assert sp.expand(factored) == expanded
+
+def test_factor_does_not_drop_linear_factor_with_extension_true():
+    expr = (x - 1)*(y - 1)
+    expanded = sp.expand(expr)
+    factored = sp.factor(expanded, extension=True)
+    assert sp.expand(factored) == expanded
+
+def test_factor_with_sqrt2_extension_multivariate_linear():
+    s2 = sp.sqrt(2)
+    expr = (x - s2*y)*(z - s2*t)
+    expanded = sp.expand(expr)
+    factored = sp.factor(expanded, extension=[s2])
+    assert sp.expand(factored) == expanded
+
+def test_factor_with_sqrt2_extension_preserves_unrelated_factor():
+    s2 = sp.sqrt(2)
+    expr = (x - 1)*(y - 1)
+    expanded = sp.expand(expr)
+    factored = sp.factor(expanded, extension=[s2])
+    assert sp.expand(factored) == expanded
+
+def test_factor_with_repeated_factors_and_extension():
+    expr = (x - 1)*(y - 1)**2
+    expanded = sp.expand(expr)
+    factored = sp.factor(expanded, extension=[I])
+    assert sp.expand(factored) == expanded
+
+def test_factor_with_non_monic_coeff_and_extension():
+    expr = (2*x - 2)*(y - 1)
+    expanded = sp.expand(expr)
+    factored = sp.factor(expanded, extension=[I])
+    assert sp.expand(factored) == expanded
+
+def test_factor_mixture_of_algebraic_and_rational_with_extension_true():
+    s3 = sp.sqrt(3)
+    expr = (x - s3)*(y - 1)
+    expanded = sp.expand(expr)
+    factored = sp.factor(expanded, extension=True)
+    assert sp.expand(factored) == expanded
+
+def test_factor_multivariate_mixed_terms_extension_I():
+    expr = (x - I*y)*(y - 1)
+    expanded = sp.expand(expr)
+    factored = sp.factor(expanded, extension=[I])
+    assert sp.expand(factored) == expanded
+
+def test_factor_constant_multiple_extension_I():
+    expr = 3*(x - 1)*(y - 1)
+    expanded = sp.expand(expr)
+    factored = sp.factor(expanded, extension=[I])
+    assert sp.expand(factored) == expanded
+def test_factor_list_single_factor_extension_I_multivariate_irreducible():
+    coeff, factors = sp.factor_list(x**2 + y**2 + 1, extension=[I])
+    assert len(factors) == 1
+    recon = coeff
+    for fct, k in factors:
+        recon *= fct**k
+    assert sp.expand(recon) == x**2 + y**2 + 1
+
+def test_factor_list_single_factor_extension_sqrt2_multivariate_irreducible():
+    s2 = sp.sqrt(2)
+    coeff, factors = sp.factor_list(x**2 + y**2 + 1, extension=[s2])
+    assert len(factors) == 1
+    recon = coeff
+    for fct, k in factors:
+        recon *= fct**k
+    assert sp.expand(recon) == x**2 + y**2 + 1

EOF_114329324912
: '>>>>> Start Test Output'
PYTHONWARNINGS='ignore::UserWarning,ignore::SyntaxWarning' bin/test -C --verbose sympy/polys/tests/test_factor_extension.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout b9179e80d2daa1bb6cba1ffe35ca9e6612e115c9 sympy/polys/tests/test_factor_extension.py
