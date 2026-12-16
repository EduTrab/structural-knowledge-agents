#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff 1659712001810f5fc563a443949f8e3bb38af4bd
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .
git checkout 1659712001810f5fc563a443949f8e3bb38af4bd sympy/matrices/tests/test_bareiss_issue13835.py
git apply -v - <<'EOF_114329324912'
diff --git a/sympy/matrices/tests/test_bareiss_issue13835.py b/sympy/matrices/tests/test_bareiss_issue13835.py
new file mode 100644
index 000000000..e9662c674
--- /dev/null
+++ b/sympy/matrices/tests/test_bareiss_issue13835.py
@@ -0,0 +1,72 @@
+from sympy import Matrix, symbols, simplify
+
+def test_issue_13835_progression_rows_zero_det_bareiss():
+    # Matrix with rows j: [i + a*j for i in range(n)]
+    # Rank at most 2, so det == 0 for n >= 3
+    a = symbols('a')
+    M = lambda n: Matrix([[i + a*j for i in range(n)] for j in range(n)])
+    # Include several sizes including those that previously gave nan/exception
+    for n in (3, 4, 5, 6):
+        det_bareiss = M(n).det(method="bareiss")
+        assert simplify(det_bareiss) == 0
+
+def test_issue_13835_matches_berkowitz_for_problem_sizes():
+    a = symbols('a')
+    M = lambda n: Matrix([[i + a*j for i in range(n)] for j in range(n)])
+    for n in (5,):
+        Mb = M(n)
+        det_bareiss = Mb.det(method="bareiss")
+        det_berkowitz = Mb.det(method="berkowitz")
+        assert simplify(det_bareiss - det_berkowitz) == 0
+        assert simplify(det_bareiss) == 0
+
+def test_bareiss_pivot_zero_after_expand_mul():
+    # Construct a matrix whose (0,0) entry is zero only after expand_mul,
+    # so Bareiss must skip it as a pivot and select the next nonzero row.
+    x, y, b, c, f, g = symbols('x y b c f g')
+    z = (x + y)*(x - y) - (x**2 - y**2)  # expands to 0
+    # First column has z (==0) then 1 then 0 to force a single pivot skip
+    A = Matrix([
+        [z, b, c],
+        [1, 0, 0],
+        [0, f, g],
+    ])
+    # Expected determinant by expansion along first column:
+    # det(A) = - det([[b, c], [f, g]]) = -(b*g - c*f) = -b*g + c*f
+    expected = - (b*g - c*f)
+    det_bareiss = A.det(method="bareiss")
+    det_berkowitz = A.det(method="berkowitz")
+    assert simplify(det_bareiss - expected) == 0
+    assert simplify(det_bareiss - det_berkowitz) == 0
+
+def test_random_complex_number_rational_tolerance_controls_nsimplify():
+    # Cover randtest.random_complex_number() lines where uniform is called
+    # and nsimplify is invoked with a given tolerance.
+    import sympy.utilities.randtest as rt
+    from sympy import Rational
+    orig_uniform = rt.uniform
+    try:
+        # Deterministic sequence for A (real) and B (imag) parts
+        seq = [0.3334001, -0.5002]
+        def fake_uniform(a, c):
+            return seq.pop(0)
+        rt.uniform = fake_uniform
+
+        # Case 1: rational=False should return raw floats A + I*B
+        z = rt.random_complex_number(rational=False)
+        r, i = z.as_real_imag()
+        assert abs(float(r) - 0.3334001) < 1e-12
+        assert abs(float(i) - (-0.5002)) < 1e-12
+
+        # Reset sequence and test rational=True with tolerance
+        seq = [0.3334001, -0.5002]
+        rt.uniform = fake_uniform
+        zq = rt.random_complex_number(rational=True, tolerance=1e-3)
+        rq, iq = zq.as_real_imag()
+        # Should return rational approximations within the tolerance
+        assert rq.is_Rational
+        assert iq.is_Rational
+        assert abs(float(rq) - 0.3334001) <= 1e-3
+        assert abs(float(iq) - (-0.5002)) <= 1e-3
+    finally:
+        rt.uniform = orig_uniform

EOF_114329324912
: '>>>>> Start Test Output'
PYTHONWARNINGS='ignore::UserWarning,ignore::SyntaxWarning' bin/test -C --verbose sympy/matrices/tests/test_bareiss_issue13835.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 1659712001810f5fc563a443949f8e3bb38af4bd sympy/matrices/tests/test_bareiss_issue13835.py
