#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff 3ff4717b6aef6086e78f01cdfa06f64ae23aed7e
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .
git checkout 3ff4717b6aef6086e78f01cdfa06f64ae23aed7e sympy/geometry/tests/test_point_issue22684_extended.py
git apply -v - <<'EOF_114329324912'
diff --git a/sympy/geometry/tests/test_point_issue22684_extended.py b/sympy/geometry/tests/test_point_issue22684_extended.py
new file mode 100644
index 0000000000..c789fcd760
--- /dev/null
+++ b/sympy/geometry/tests/test_point_issue22684_extended.py
@@ -0,0 +1,124 @@
+from sympy.core.numbers import I
+from sympy.core.parameters import evaluate
+from sympy.core.singleton import S
+from sympy.core.symbol import Symbol
+from sympy.geometry import Point, Point2D, Point3D
+from sympy.testing.pytest import raises
+
+
+def test_issue_22684_basic_context_and_keyword():
+    # Basic regression: constructing a 2D point in a non-evaluating context
+    # must not raise "Imaginary coordinates are not permitted."
+    with evaluate(False):
+        p = Point(1, 2)
+        assert isinstance(p, Point2D)
+        assert p == Point2D(1, 2)
+
+        # Same for Point2D/Point3D explicitly
+        p2 = Point2D(1, 2)
+        assert p2 == Point(1, 2)
+
+        p3 = Point3D(1, 2, 3)
+        assert isinstance(p3, Point3D)
+        assert p3 == Point3D(1, 2, 3)
+
+    # The keyword-based non-evaluating construction should also work
+    p_kw = Point(1, 2, evaluate=False)
+    assert isinstance(p_kw, Point2D)
+    assert p_kw == Point2D(1, 2)
+
+    p3_kw = Point3D(1, 2, 3, evaluate=False)
+    assert isinstance(p3_kw, Point3D)
+    assert p3_kw == Point3D(1, 2, 3)
+
+
+def test_issue_22684_zero_imaginary_parts_allowed():
+    x = Symbol('x')
+
+    # Purely real numeric with zero imaginary part is fine
+    with evaluate(False):
+        # Simple real coordinates should work unchanged
+        p2 = Point(1, 0)
+        assert isinstance(p2, Point2D)
+        assert p2.args == (1, 0)
+
+        p3 = Point3D(1, 2, 0)
+        assert isinstance(p3, Point3D)
+        assert p3.args == (1, 2, 0)
+
+        # Expressions whose imaginary part is structurally zero should not
+        # raise, regardless of whether they simplify numerically under
+        # evaluate(False).
+        expr_x = 1 + 2*x - 2*x
+        expr_y = 3 - 3
+        p = Point(expr_x, expr_y)
+        assert p.args == (expr_x, expr_y)
+
+
+
+def test_issue_22684_symbolic_unknown_imaginary_parts():
+    # For symbols with unknown real/imaginary nature, construction should not
+    # raise; the imaginary-part check must not force evaluation.
+    z = Symbol('z')        # possibly complex
+    r = Symbol('r', real=True)
+
+    with evaluate(False):
+        pz = Point(z, r)
+        assert pz.x is z
+        assert pz.y is r
+
+        # Also check 3D case
+        pz3 = Point3D(z, r, 1)
+        assert pz3.x is z
+        assert pz3.y is r
+
+    # Same via keyword
+    pz_kw = Point(z, r, evaluate=False)
+    assert pz_kw.x is z
+    assert pz_kw.y is r
+
+
+def test_issue_22684_true_imaginary_parts_still_forbidden():
+    # The original behaviour (reject points with genuine imaginary coordinates)
+    # must be preserved.
+    raises(ValueError, lambda: Point(3, I))
+    raises(ValueError, lambda: Point(2*I, I))
+    raises(ValueError, lambda: Point(3 + I, I))
+
+    with evaluate(False):
+        raises(ValueError, lambda: Point(3, I))
+        raises(ValueError, lambda: Point(2*I, I))
+        raises(ValueError, lambda: Point(3 + I, I))
+
+    # 3D points with imaginary coordinates are also forbidden
+    raises(ValueError, lambda: Point3D(1, 2, I))
+    with evaluate(False):
+        raises(ValueError, lambda: Point3D(1, 2, I))
+
+
+def test_issue_22684_S_constructor_with_evaluate_false():
+    # Mirror the original reproducer using S(...) string parsing.
+    # This should not raise after the fix.
+    from sympy import S  # local import to mirror user code
+    with evaluate(False):
+        p = S('Point2D(Integer(1),Integer(2))')
+        assert isinstance(p, Point2D)
+        assert p == Point2D(1, 2)
+
+    # And likewise with the evaluate keyword on S
+    p2 = S('Point2D(Integer(1),Integer(2))', evaluate=False)
+    assert isinstance(p2, Point2D)
+    assert p2 == Point2D(1, 2)
+
+
+def test_issue_22684_dim_defaults_zero_under_evaluate_false():
+    # When no coordinates are given but 'dim' is specified, Point should
+    # default to zeros of that dimension, even under evaluate(False).
+    with evaluate(False):
+        p2 = Point(dim=2)
+        assert isinstance(p2, Point2D)
+        assert p2.args == (S.Zero, S.Zero)
+
+        p3 = Point(dim=3)
+        assert isinstance(p3, Point3D)
+        assert p3.args == (S.Zero, S.Zero, S.Zero)

EOF_114329324912
: '>>>>> Start Test Output'
PYTHONWARNINGS='ignore::UserWarning,ignore::SyntaxWarning' bin/test -C --verbose sympy/geometry/tests/test_point_issue22684_extended.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 3ff4717b6aef6086e78f01cdfa06f64ae23aed7e sympy/geometry/tests/test_point_issue22684_extended.py
