#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff 30379ea6e225e37833a764ac2da7b7fadf5fe374
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .
git checkout 30379ea6e225e37833a764ac2da7b7fadf5fe374 sympy/core/tests/test_evalf_issue13076_ext.py
git apply -v - <<'EOF_114329324912'
diff --git a/sympy/core/tests/test_evalf_issue13076_ext.py b/sympy/core/tests/test_evalf_issue13076_ext.py
new file mode 100644
index 000000000..5758797f8
--- /dev/null
+++ b/sympy/core/tests/test_evalf_issue13076_ext.py
@@ -0,0 +1,135 @@
+from sympy import Max, Mul, Add, I, Rational, Float, S
+from sympy.abc import x, y
+
+def test_issue_13076_original_and_order_variants():
+    # Ensure no crash and result is mathematically equivalent regardless of order
+    assert Mul(Max(0, y), x, evaluate=False).evalf().equals(x*Max(0, y))
+    assert Mul(x, Max(0, y), evaluate=False).evalf().equals(x*Max(0, y))
+
+def test_issue_13076_with_numeric_and_complex_factors():
+    # integer coefficient becomes Float under evalf
+    assert Mul(2, Max(0, y), x, evaluate=False).evalf().equals(Float(2)*x*Max(0, y))
+    # rational coefficient becomes Float under evalf
+    assert Mul(Rational(1, 2), Max(0, y), x, evaluate=False).evalf().equals(Float('0.5')*x*Max(0, y))
+    # imaginary unit factor
+    assert Mul(I, Max(0, y), x, evaluate=False).evalf().equals(I*x*Max(0, y))
+
+def test_issue_13076_in_addition_and_standalone_max():
+    # addition with evaluate=False should not crash and keep structure
+    assert Add(Max(0, y), x, evaluate=False).evalf().equals(x + Max(0, y))
+    # Max alone should remain symbolic under evalf
+    assert Max(0, y).evalf().equals(Max(0, y))
+
+def test_issue_13076_with_substitutions_affecting_max():
+    # Substituting before evalf should simplify Max according to substitution
+    assert Mul(Max(0, y), x, evaluate=False).subs({y: -2}).evalf().equals(S.Zero)
+    assert Mul(Max(0, y), x, evaluate=False).subs({y: 3}).evalf().equals(Float(3)*x)
+
+def test_issue_13076_nested_power():
+    # nested Max in a power inside Mul should keep structure under evalf
+    assert Mul(Max(0, y)**2, x, evaluate=False).evalf().equals(x*Max(0, y)**2)
+
+
+def test_issue_13076_imag_non_numeric_notimplemented():
+    # Construct an expression whose imaginary part is symbolic and not a number
+    # Use core evalf to trigger the fallback path and ensure NotImplementedError is raised
+    from sympy.core.evalf import evalf as core_evalf
+    expr = Max(0, y) + I*Max(0, y)
+    try:
+        core_evalf(expr, 15, {})
+    except NotImplementedError:
+        # Expected: both real and imaginary parts are non-numeric -> fallback raises
+        assert True
+    else:
+        # If no exception is raised, fail the test
+        assert False
+
+def test_issue_13076_imag_branch_notimplemented():
+    # Trigger the fallback evalf path where re is numeric but im is non-numeric,
+    # causing the NotImplementedError at the imag branch (line 1313).
+    from sympy.core.evalf import evalf as core_evalf
+    from sympy.core.function import Function
+    from sympy import I
+    from sympy.abc import y
+
+    class Foo(Function):
+        @classmethod
+        def eval(cls):
+            return None
+        def _eval_evalf(self, prec):
+            # Real part is numeric (1), imaginary part is symbolic (y)
+            return 1 + I*y
+
+    expr = Foo()
+    try:
+        core_evalf(expr, 15, {})
+    except NotImplementedError:
+        assert True
+    else:
+        assert False
+def test_issue_13076_core_evalf_precision_markers_real_only():
+    # Fallback path: _eval_evalf returns a purely real numeric value.
+    # Expect: im is None and im_acc is None; re_acc should equal the provided precision.
+    from sympy.core.evalf import evalf as core_evalf
+    from sympy.core.function import Function
+    from sympy import Rational
+
+    class RealOnly(Function):
+        @classmethod
+        def eval(cls):
+            return None
+        def _eval_evalf(self, prec):
+            # Purely real value (no imaginary part)
+            return Rational(1, 3)
+
+    re, im, re_acc, im_acc = core_evalf(RealOnly(), 80, {})
+    assert im is None
+    assert im_acc is None
+    assert re is not None
+    assert re_acc == 80
+
+
+def test_issue_13076_core_evalf_precision_markers_imag_only():
+    # Fallback path: _eval_evalf returns a purely imaginary numeric value.
+    # Expect: re is None and re_acc is None; im_acc should equal the provided precision.
+    from sympy.core.evalf import evalf as core_evalf
+    from sympy.core.function import Function
+    from sympy import I, Rational
+
+    class ImagOnly(Function):
+        @classmethod
+        def eval(cls):
+            return None
+        def _eval_evalf(self, prec):
+            # Purely imaginary value (no real part)
+            return I*Rational(1, 3)
+
+    re, im, re_acc, im_acc = core_evalf(ImagOnly(), 80, {})
+    assert re is None
+    assert re_acc is None
+    assert im is not None
+    assert im_acc == 80
+def test_issue_13076_imag_only_non_numeric_notimplemented():
+    # Fallback path: _eval_evalf returns a purely imaginary non-numeric value
+    # with real part exactly zero and imaginary part symbolic-real.
+    # Gold: raises NotImplementedError; Mutated: incorrectly treats imag as None.
+    from sympy.core.evalf import evalf as core_evalf
+    from sympy.core.function import Function
+    from sympy import I, Max, symbols
+
+    yr = symbols('yr', real=True)
+
+    class ImagNonNum(Function):
+        @classmethod
+        def eval(cls):
+            return None
+        def _eval_evalf(self, prec):
+            # Purely imaginary but non-numeric (due to Max and symbolic yr)
+            return I*Max(0, yr)
+
+    try:
+        core_evalf(ImagNonNum(), 15, {})
+    except NotImplementedError:
+        assert True
+    else:
+        assert False

EOF_114329324912
: '>>>>> Start Test Output'
PYTHONWARNINGS='ignore::UserWarning,ignore::SyntaxWarning' bin/test -C --verbose sympy/core/tests/test_evalf_issue13076_ext.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 30379ea6e225e37833a764ac2da7b7fadf5fe374 sympy/core/tests/test_evalf_issue13076_ext.py
