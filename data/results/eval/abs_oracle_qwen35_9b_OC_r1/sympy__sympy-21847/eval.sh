#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff d9b18c518d64d0ebe8e35a98c2fb519938b9b151
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .
git checkout d9b18c518d64d0ebe8e35a98c2fb519938b9b151 sympy/polys/tests/test_monomials_min_degrees_extended.py
git apply -v - <<'EOF_114329324912'
diff --git a/sympy/polys/tests/test_monomials_min_degrees_extended.py b/sympy/polys/tests/test_monomials_min_degrees_extended.py
new file mode 100644
index 0000000000..de7ce78023
--- /dev/null
+++ b/sympy/polys/tests/test_monomials_min_degrees_extended.py
@@ -0,0 +1,144 @@
+from sympy.polys.monomials import itermonomials
+from sympy.core import S, symbols
+from sympy.abc import x, y, z
+
+
+def _total_degree(expr, vars):
+    powers = dict.fromkeys(vars, 0)
+    for base, exp in expr.as_powers_dict().items():
+        if base in powers:
+            powers[base] += int(exp)
+    return sum(powers.values())
+
+
+def test_itermonomials_commutative_scalar_min_equals_max():
+    xs = [x, y]
+    mons = set(itermonomials(xs, 3, 3))
+    expected = {x**3, x**2*y, x*y**2, y**3}
+    assert mons == expected
+    for m in mons:
+        assert _total_degree(m, xs) == 3
+
+
+def test_itermonomials_commutative_scalar_min_less_than_max():
+    xs = [x, y]
+    mons = set(itermonomials(xs, 3, 2))
+    expected = {x**2, x*y, y**2, x**3, x**2*y, x*y**2, y**3}
+    assert mons == expected
+    for m in mons:
+        td = _total_degree(m, xs)
+        assert 2 <= td <= 3
+
+
+def test_itermonomials_commutative_three_vars_min_equals_max():
+    x1, x2, x3 = symbols('x1 x2 x3')
+    vars_ = [x1, x2, x3]
+    mons = set(itermonomials(vars_, 3, 3))
+    # All commutative monomials of total degree 3 in 3 variables: C(3+3-1,3)=10
+    assert len(mons) == 10
+    for m in mons:
+        assert _total_degree(m, vars_) == 3
+    # spot-check some cross terms
+    assert x1*x2**2 in mons
+    assert x2*x3**2 in mons
+    assert x1*x2*x3 in mons
+
+
+def test_itermonomials_commutative_three_vars_min_less_than_max():
+    x1, x2, x3 = symbols('x1 x2 x3')
+    vars_ = [x1, x2, x3]
+    mons = set(itermonomials(vars_, 4, 2))
+    for m in mons:
+        td = _total_degree(m, vars_)
+        assert 2 <= td <= 4
+    # ensure some lower and higher degree mixed terms are present
+    assert x1*x2 in mons
+    assert x1**2*x2 in mons
+    assert x1*x2*x3 in mons
+    assert x1**2*x2**2 in mons
+
+
+def test_itermonomials_commutative_empty_when_min_gt_max():
+    xs = [x, y]
+    assert set(itermonomials(xs, 2, 3)) == set()
+    assert set(itermonomials(xs, 0, 1)) == set()
+
+
+def test_itermonomials_commutative_scalar_vs_list_max_with_min():
+    xs = [x, y]
+    # scalar max=3 is "total degree <=3"
+    scalar = set(itermonomials(xs, 3, 2))
+    # list max=[3,3] restricts per-variable exponents but still filters by total degree via min
+    lst = set(itermonomials(xs, [3, 3], [0, 0]))
+    # filter list version by total degree>=2 to compare
+    lst_td_ge2 = {m for m in lst if _total_degree(m, xs) >= 2}
+    assert scalar.issubset(lst_td_ge2)
+
+
+def test_itermonomials_noncommutative_min_equals_max_degree():
+    i, j, k = symbols('i j k', commutative=False)
+    vars_ = [i, j, k]
+    mons = set(itermonomials(vars_, 2, 2))
+    # All length-2 words over 3 letters: 3^2 = 9
+    assert len(mons) == 9
+    expected = {a*b for a in vars_ for b in vars_}
+    assert mons == expected
+
+
+def test_itermonomials_noncommutative_min_range():
+    i, j, k = symbols('i j k', commutative=False)
+    vars_ = [i, j, k]
+    mons = set(itermonomials(vars_, 3, 2))
+    # must include all words of length 2 and 3
+    length2 = {a*b for a in vars_ for b in vars_}
+    length3 = {a*b*c for a in vars_ for b in vars_ for c in vars_}
+    assert length2.issubset(mons)
+    assert length3.issubset(mons)
+    # only lengths 2 or 3 are permitted by min/max
+    for m in mons:
+        td = _total_degree(m, vars_)
+        assert 2 <= td <= 3
+
+
+def test_itermonomials_mixed_comm_and_noncomm_min_degree():
+    x_c = symbols('x_c')
+    i_nc, j_nc = symbols('i_nc j_nc', commutative=False)
+    # x_c commutative, i_nc/j_nc non-commutative
+    vars_ = [x_c, i_nc, j_nc]
+    mons = set(itermonomials(vars_, 2, 2))
+    # Unique degree-2 monomials under mixed commutativity:
+    expected = {x_c**2, x_c*i_nc, x_c*j_nc, i_nc**2, i_nc*j_nc, j_nc*i_nc, j_nc**2}
+    assert mons == expected
+    for m in mons:
+        td = _total_degree(m, vars_)
+        assert td == 2
+
+def test_itermonomials_default_min_degrees_list_path():
+    # When max_degrees is a list and min_degrees is omitted, it should default to [0]*n
+    xs = [x, y]
+    mons = set(itermonomials(xs, [1, 2]))
+    expected = {S.One, x, y, y**2, x*y, x*y**2}
+    assert mons == expected
+
+def test_itermonomials_default_min_degree_scalar_path():
+    # When max_degrees is a scalar and min_degrees is omitted, it should default to 0
+    xs = [x, y]
+    mons = set(itermonomials(xs, 2))
+    expected = {S.One, x, y, x**2, y**2, x*y}
+    assert mons == expected
+
+def test_itermonomials_noncommutative_min_ge1_no_duplicates():
+    i, j, k = symbols('i j k', commutative=False)
+    vars_ = [i, j, k]
+    mons = list(itermonomials(vars_, 2, 1))
+    # Expect unique monomials only: 3 single-letter + 9 two-letter = 12
+    assert len(mons) == 12
+    # Single-letter monomials should not be duplicated due to different positions of 1
+    assert mons.count(i) == 1
+    assert mons.count(j) == 1
+    assert mons.count(k) == 1
+    # Spot-check presence of some length-2 words
+    assert i*j in mons
+    assert j*i in mons
+    assert i*i in mons
+    assert k*k in mons

EOF_114329324912
: '>>>>> Start Test Output'
PYTHONWARNINGS='ignore::UserWarning,ignore::SyntaxWarning' bin/test -C --verbose sympy/polys/tests/test_monomials_min_degrees_extended.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout d9b18c518d64d0ebe8e35a98c2fb519938b9b151 sympy/polys/tests/test_monomials_min_degrees_extended.py
