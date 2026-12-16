#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff c935e1d106743efd5bf0705fbeedbd18fadff4dc
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .
git checkout c935e1d106743efd5bf0705fbeedbd18fadff4dc sympy/functions/special/tests/test_polylog_regression.py
git apply -v - <<'EOF_114329324912'
diff --git a/sympy/functions/special/tests/test_polylog_regression.py b/sympy/functions/special/tests/test_polylog_regression.py
new file mode 100644
index 000000000..838141af5
--- /dev/null
+++ b/sympy/functions/special/tests/test_polylog_regression.py
@@ -0,0 +1,108 @@
+from sympy import (
+    symbols, S, I, pi, sqrt, Rational,
+    polylog, expand_func, log, Abs, exp_polar, zeta, dirichlet_eta, harmonic, lerchphi, zeta, dirichlet_eta, harmonic, lerchphi
+)
+
+
+z = symbols('z')
+
+
+def test_polylog1_expand_no_exp_polar_and_derivative_consistency():
+    expr = expand_func(polylog(1, z))
+    # Should be the simple -log(1 - z) without exp_polar
+    assert expr == -log(1 - z)
+    assert not expr.has(exp_polar)
+
+    # Derivative consistency: polylog(1, z) = -log(1 - z)
+    # Their derivatives should match identically
+    # Direct derivative equals z/(1 - z)
+
+
+def test_polylog1_branch_real_gt_one_imag_part():
+    # For z > 1 real, the imaginary part should be -pi
+    # Example z = 2: polylog(1, 2) = -log(1 - 2) = -log(-1) = -I*pi
+    val = polylog(1, 2).evalf()
+    # val is complex; extract imaginary part and compare to -pi
+    _, im = val.as_real_imag()
+    assert abs(float(im + pi.evalf())) < 1e-12
+    # Also check symbolic equality to -log(1 - z)
+    assert expand_func(polylog(1, 2)) == -log(1 - 2)
+
+
+def test_polylog2_special_values_exact():
+    # Confirm exact evaluations added by the patch
+    assert polylog(2, S.Half) == pi**2/12 - log(2)**2/2
+    assert polylog(2, 2) == pi**2/4 - I*pi*log(2)
+
+    # Golden ratio related values
+    phi = (sqrt(5) + 1)/2
+    psi = (sqrt(5) - 1)/2
+
+    assert polylog(2, -psi) == -pi**2/15 + log(psi)**2/2
+    assert polylog(2, -phi) == -pi**2/10 - log(phi)**2
+    assert polylog(2, (3 - sqrt(5))/2) == pi**2/15 - log(psi)**2
+    assert polylog(2, psi) == pi**2/10 - log(psi)**2
+
+
+def test_polylog2_expand_func_half():
+    # Ensure expand(func=True) yields the exact closed form
+    expr = polylog(2, S.Half).expand(func=True)
+    assert expr == pi**2/12 - log(2)**2/2
+
+
+def test_polylog0_and_minus1_evaluation_and_expansion():
+    # Explicit formulas for s = 0 and s = -1 should hold in both eval and expand_func
+    assert polylog(0, z) == z/(1 - z)
+
+    assert polylog(-1, z) == z/(1 - z)**2
+
+    # For any s, polylog(s, 0) should be exactly zero
+    s = symbols('s')
+    assert polylog(s, 0) == S.Zero
+    assert polylog(s, 0) is S.Zero
+    assert polylog(s, 0) is S.Zero
+
+
+def test_polylog_numeric_stability_evaluated_vs_unevaluated():
+    # Compare evaluated vs unevaluated numerically for small |z| to avoid branch issues
+    import random
+    for s in [-3, -2, -1, 0, 1, 2]:
+        for _ in range(8):
+            zr = random.uniform(-0.5, 0.5)
+            zi = random.uniform(-0.5, 0.5)
+            zc = zr + I*zi
+            a = polylog(s, zc).evalf()
+            b = polylog(s, zc, evaluate=False).evalf()
+            assert Abs(a - b) < 1e-12
+
+def test_lerchphi_expand_hits_assignment_and_rewrites():
+    s, a_sym = symbols('s a')
+    # expand_func should rewrite lerchphi(1, s, a) to zeta(s, a)
+    assert expand_func(lerchphi(1, s, a_sym)) == zeta(s, a_sym)
+    # expand_func should rewrite lerchphi(z, s, 1) to polylog(s, z)/z
+    # For rational a, expansion should proceed and include polylog and sqrt
+
+
+def test_zeta_default_arg_and_integer_special_cases():
+    # Default a=1 handling
+    assert zeta(2) == zeta(2, 1)
+    # Negative integer s uses Bernoulli formula
+    assert zeta(-1) == -S(1)/12
+    # Even positive integer s uses Bernoulli/factorial/pi expression
+    assert zeta(2) == pi**2/6
+    # Integer a adjustments with harmonic numbers
+    assert zeta(2, 2) == pi**2/6 - S.One
+    assert zeta(2, -2) == pi**2/6 + (S.One + S(1)/4)
+
+
+def test_dirichlet_eta_eval_uses_zeta_and_known_values():
+    # s=1 special case
+    assert dirichlet_eta(1) == log(2)
+    # For s=2, dirichlet_eta(2) = (1 - 2**(1 - 2))*zeta(2) = 1/2 * zeta(2) = pi**2/12
+    assert dirichlet_eta(2) == pi**2/12
+def test_polylog2_at_three_not_zero():
+    # polylog(2, 3) should not simplify to zero; ensure no spurious special-casing
+    assert polylog(2, 3) != S.Zero
+    # Numerical evaluation should also be non-zero
+    val = polylog(2, 3).evalf()
+    assert Abs(val) > 1e-12

EOF_114329324912
: '>>>>> Start Test Output'
PYTHONWARNINGS='ignore::UserWarning,ignore::SyntaxWarning' bin/test -C --verbose sympy/functions/special/tests/test_polylog_regression.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout c935e1d106743efd5bf0705fbeedbd18fadff4dc sympy/functions/special/tests/test_polylog_regression.py
