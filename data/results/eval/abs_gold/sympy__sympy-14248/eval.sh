#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff 9986b38181cdd556a3f3411e553864f11912244e
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .
git checkout 9986b38181cdd556a3f3411e553864f11912244e sympy/printing/tests/test_matrixsymbol_sign_printing_ext.py
git apply -v - <<'EOF_114329324912'
diff --git a/sympy/printing/tests/test_matrixsymbol_sign_printing_ext.py b/sympy/printing/tests/test_matrixsymbol_sign_printing_ext.py
new file mode 100644
index 000000000..0e2d01124
--- /dev/null
+++ b/sympy/printing/tests/test_matrixsymbol_sign_printing_ext.py
@@ -0,0 +1,114 @@
+from sympy import MatrixSymbol, Rational
+from sympy.printing.pretty.pretty import pretty
+from sympy.printing.latex import latex
+
+def test_str_matrixsymbol_negative_and_subtraction():
+    A = MatrixSymbol("A", 2, 2)
+    B = MatrixSymbol("B", 2, 2)
+
+    # Basic negative MatMul should print with a leading minus, not (-1)*
+    assert str(-A*B) == "-A*B"
+
+    # Combination of subtraction and product terms: negatives should be shown with '-' and proper ordering
+    s = str(A - A*B - B)
+    assert "(-1)" not in s
+    assert "+ -" not in s
+    assert s.count('-') == 2
+    assert "A*B" in s and "B" in s and "A" in s
+
+    # Parenthesized MatAdd as a factor with negative coefficient should be grouped
+    s = str(A*B - (A + B))
+    assert "(-1)" not in s
+    assert "(A + B)" in s and "A*B" in s
+    assert ("-(A + B)" in s) or (" - (A + B)" in s)
+
+    # Multiple negatives in addition should not show "+ -" or "(-1)*"
+    s = str((-A*B) + (-B) + A)
+    assert "(-1)" not in s
+    assert "+ -" not in s
+    assert s.count('-') == 2
+    assert "A*B" in s and "B" in s and "A" in s
+
+    # Negative numeric coefficient should show leading minus
+    s = str(-2*A*B + A)
+    assert "(-1)" not in s
+    assert "-2*" in s
+    assert "A*B" in s and "A" in s
+
+    # Negative rational numeric coefficient should show leading minus
+    s = str(-Rational(1, 2)*A*B + A)
+    assert "(-1)" not in s
+    assert "1/2" in s and "A*B" in s and "A" in s
+    assert ("-1/2" in s) or ("-(1/2)" in s) or ("- (1/2)" in s)
+
+
+def test_latex_matrixsymbol_negative_and_subtraction():
+    A = MatrixSymbol("A", 2, 2)
+    B = MatrixSymbol("B", 2, 2)
+    C = MatrixSymbol("C", 2, 2)
+
+    # Basic negative
+    assert latex(-A) == r"-A"
+
+    # Negative MatMul with scalar integer coefficient
+    s = latex(-2*A*B)
+    assert s.startswith(r"-2 ")
+    assert "A B" in s
+
+    # Negative rational coefficient should show as -\frac{1}{2}
+    s = latex(-Rational(1, 2)*A*B + A)
+    assert r"-\frac{1}{2} A B" in s and "A" in s
+
+    # Combination of subtraction and product terms
+    s = latex(A - A*B - B)
+    assert "(-1)" not in s and "+ -" not in s
+    assert s.count('-') == 2
+    assert "A B" in s and "B" in s and "A" in s
+
+    # Multiple negatives/addends ordering with triple product
+    s = latex(A - A*B*C)
+    assert ("-A B C" in s) or (" - A B C" in s)
+    assert "A" in s
+
+    # Sum of negative products
+    s = latex(-A*B - A*B*C - B)
+    assert "(-1)" not in s
+    assert ("-A B" in s or " - A B" in s) and ("-A B C" in s or " - A B C" in s) and ("-B" in s or " - B" in s)
+
+
+    assert latex(A + B) == r"A + B"
+    assert latex(A*B) == r"A B"
+    assert latex(A*(A + B)) == r"A \left(A + B\right)"
+def test_pretty_matrixsymbol_negative_and_subtraction():
+    A = MatrixSymbol("A", 2, 2)
+    B = MatrixSymbol("B", 2, 2)
+    C = MatrixSymbol("C", 2, 2)
+
+    # Pretty prints ascii with a dot for multiplication; ensure negatives do not show (-1)*
+    assert pretty(-A*B*C) == "-A⋅B⋅C"
+
+    # Basic subtraction prints with '-' signs
+    s = pretty(A - B)
+    assert "(-1)" not in s
+    assert "A" in s and "B" in s
+    assert ("-B + A" in s) or ("A - B" in s)
+
+    # Mixed subtraction/multiplication with proper grouping
+    s = pretty(A*B - (A + B))
+    assert "(-1)" not in s
+    assert "(A + B)" in s and "A⋅B" in s
+    assert ("-(A + B)" in s) or (" - (A + B)" in s)
+
+    # Negative integer coefficient
+    s = pretty(-2*A*B + A)
+    assert "-2⋅A⋅B" in s and "A" in s
+
+    # Negative rational coefficient
+    s = pretty(-Rational(1, 2)*A*B + A)
+    assert "1/2⋅A⋅B" in s and "A" in s and "-" in s
+
+    # More complex combination similar to SO example
+    s = pretty(A - A*B - B)
+    assert "(-1)" not in s
+    assert s.count('-') == 2
+    assert "A⋅B" in s and "B" in s and "A" in s

EOF_114329324912
: '>>>>> Start Test Output'
PYTHONWARNINGS='ignore::UserWarning,ignore::SyntaxWarning' bin/test -C --verbose sympy/printing/tests/test_matrixsymbol_sign_printing_ext.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 9986b38181cdd556a3f3411e553864f11912244e sympy/printing/tests/test_matrixsymbol_sign_printing_ext.py
