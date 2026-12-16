#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff 479939f8c65c8c2908bbedc959549a257a7c0b0b
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .
git checkout 479939f8c65c8c2908bbedc959549a257a7c0b0b sympy/matrices/expressions/tests/test_identity_sums.py tests/test_identity_sums.py
git apply -v - <<'EOF_114329324912'
diff --git a/sympy/matrices/expressions/tests/test_identity_sums.py b/sympy/matrices/expressions/tests/test_identity_sums.py
new file mode 100644
index 000000000..97a593e44
--- /dev/null
+++ b/sympy/matrices/expressions/tests/test_identity_sums.py
@@ -0,0 +1,58 @@
+from sympy import symbols, Symbol, Sum, Identity, MatrixSymbol
+from sympy import Q as Query
+from sympy import ask, assuming, refine
+from sympy.functions.special.tensor_functions import KroneckerDelta
+
+def test_identity_entry_is_kronecker_delta_and_not_zero_symbolic():
+    n = Symbol('n', integer=True, positive=True)
+    i, j = symbols('i j')
+    In = Identity(n)
+
+    expr = In._entry(i, j)
+    # Should not be simplified to zero for symbolic i, j
+    assert expr != 0
+    # Should structurally contain a KroneckerDelta for undecidable equality of i and j
+    assert expr.has(KroneckerDelta)
+
+    # Concrete evaluation when indices coincide or not
+    assert expr.subs({i: 2, j: 2}).doit() == 1
+    assert expr.subs({i: 1, j: 2}).doit() == 0
+
+def test_identity_double_sum_equals_n_multiple_forms_and_orders():
+    n = Symbol('n', integer=True, positive=True)
+    i, j = symbols('i j')
+    In = Identity(n)
+    entry = In._entry
+
+    for N in [1, 3, 5]:
+        # Multi-limits Sum
+        assert Sum(entry(i, j), (i, 0, n-1), (j, 0, n-1)).subs(n, N).doit() == N
+        # Nested Sum i then j
+        assert Sum(Sum(entry(i, j), (i, 0, n-1)), (j, 0, n-1)).subs(n, N).doit() == N
+        # Nested Sum j then i (order independence)
+        assert Sum(Sum(entry(i, j), (j, 0, n-1)), (i, 0, n-1)).subs(n, N).doit() == N
+
+def test_identity_diagonal_sum_and_row_col_edge_cases():
+    n = Symbol('n', integer=True, positive=True)
+    i, j = symbols('i j')
+
+    # Diagonal sum should be n (test with substitution to avoid overassumptions)
+    In = Identity(n)
+    for N in [2, 4]:
+        assert Sum(In._entry(i, i), (i, 0, n-1)).subs(n, N).doit() == N
+
+    # Fixed column within range sums to 1
+    N = 4
+    i = symbols('i')
+    InN = Identity(N)
+    assert Sum(InN._entry(i, 1), (i, 0, N-1)).doit() == 1
+
+    # Fixed column out of range (j=10) yields 0 for sum over i=0..N-1
+    assert Sum(InN._entry(i, 10), (i, 0, N-1)).doit() == 0
+
+    # Fixed row sums: sum over j of In[2, j] is 1
+    j = symbols('j')
+    assert Sum(InN._entry(2, j), (j, 0, N-1)).doit() == 1
+    # Out of range row index gives 0 when summing over valid columns
+    assert Sum(InN._entry(10, j), (j, 0, N-1)).doit() == 0
+
diff --git a/tests/test_identity_sums.py b/tests/test_identity_sums.py
new file mode 100644
index 000000000..131a53a22
--- /dev/null
+++ b/tests/test_identity_sums.py
@@ -0,0 +1,79 @@
+import pytest
+from sympy import symbols, Symbol, Sum, Identity, MatrixSymbol
+from sympy import Q as Query
+from sympy import ask, assuming, refine
+from sympy.functions.special.tensor_functions import KroneckerDelta
+
+def test_identity_entry_is_kronecker_delta_and_not_zero_symbolic():
+    n = Symbol('n', integer=True, positive=True)
+    i, j = symbols('i j', integer=True)
+    In = Identity(n)
+
+    expr = In[i, j]
+    # Should not be simplified to zero for symbolic i, j
+    assert expr != 0
+    # Should structurally contain a KroneckerDelta for undecidable equality of i and j
+    assert expr.has(KroneckerDelta)
+
+    # Concrete evaluation when indices coincide or not
+    assert expr.subs({i: 2, j: 2}).doit() == 1
+    assert expr.subs({i: 1, j: 2}).doit() == 0
+
+def test_identity_double_sum_equals_n_multiple_forms_and_orders():
+    n = Symbol('n', integer=True, positive=True)
+    i, j = symbols('i j', integer=True)
+    In = Identity(n)
+
+    for N in [1, 3, 5]:
+        # Multi-limits Sum
+        assert Sum(In[i, j], (i, 0, n-1), (j, 0, n-1)).subs(n, N).doit() == N
+        # Nested Sum i then j
+        assert Sum(Sum(In[i, j], (i, 0, n-1)), (j, 0, n-1)).subs(n, N).doit() == N
+        # Nested Sum j then i (order independence)
+        assert Sum(Sum(In[i, j], (j, 0, n-1)), (i, 0, n-1)).subs(n, N).doit() == N
+
+def test_identity_diagonal_sum_and_row_col_edge_cases():
+    n = Symbol('n', integer=True, positive=True)
+    i, j = symbols('i j', integer=True)
+
+    # Diagonal sum should be n (test with substitution to avoid overassumptions)
+    In = Identity(n)
+    for N in [2, 4]:
+        assert Sum(In[i, i], (i, 0, n-1)).subs(n, N).doit() == N
+
+    # Fixed column within range sums to 1
+    N = 4
+    i = symbols('i', integer=True)
+    InN = Identity(N)
+    assert Sum(InN[i, 1], (i, 0, N-1)).doit() == 1
+
+    # Fixed column out of range (j=10) yields 0 for sum over i=0..N-1
+    assert Sum(InN[i, 10], (i, 0, N-1)).doit() == 0
+
+    # Fixed row sums: sum over j of In[2, j] is 1
+    j = symbols('j', integer=True)
+    assert Sum(InN[2, j], (j, 0, N-1)).doit() == 1
+    # Out of range row index gives 0 when summing over valid columns
+    assert Sum(InN[10, j], (j, 0, N-1)).doit() == 0
+
+def test_orthogonal_refine_identity_and_sum():
+    n = Symbol('n', integer=True, positive=True)
+    i, j = symbols('i j', integer=True)
+    M = MatrixSymbol('M', n, n)
+
+    with assuming(Query.orthogonal(M)):
+        e = refine((M.T * M).doit())
+
+    # Should refine to identity
+    assert e == Identity(n)
+
+    # Check identity properties via assumptions
+    assert ask(Query.diagonal(e)) is True
+    assert ask(Query.integer_elements(e)) is True
+
+    # Diagonal sum equals n (with substitution to numeric)
+    assert Sum(e[i, i], (i, 0, n-1)).subs(n, 3).doit() == 3
+
+    # Total sum over all entries equals n (various summation forms)
+    assert Sum(Sum(e[i, j], (i, 0, n-1)), (j, 0, n-1)).subs(n, 3).doit() == 3
+    assert Sum(e[i, j], (i, 0, n-1), (j, 0, n-1)).subs(n, 5).doit() == 5

EOF_114329324912
: '>>>>> Start Test Output'
PYTHONWARNINGS='ignore::UserWarning,ignore::SyntaxWarning' bin/test -C --verbose sympy/matrices/expressions/tests/test_identity_sums.py tests/test_identity_sums.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 479939f8c65c8c2908bbedc959549a257a7c0b0b sympy/matrices/expressions/tests/test_identity_sums.py tests/test_identity_sums.py
