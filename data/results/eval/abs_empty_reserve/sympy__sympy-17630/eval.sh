#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff 58e78209c8577b9890e957b624466e5beed7eb08
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .
git checkout 58e78209c8577b9890e957b624466e5beed7eb08 sympy/matrices/expressions/tests/test_blockmatrix_extended_issue17624.py sympy/matrices/expressions/tests/test_matadd_extended_zero.py
git apply -v - <<'EOF_114329324912'
diff --git a/sympy/matrices/expressions/tests/test_blockmatrix_extended_issue17624.py b/sympy/matrices/expressions/tests/test_blockmatrix_extended_issue17624.py
new file mode 100644
index 0000000000..b67b1aa531
--- /dev/null
+++ b/sympy/matrices/expressions/tests/test_blockmatrix_extended_issue17624.py
@@ -0,0 +1,95 @@
+from sympy.matrices.expressions.blockmatrix import BlockMatrix, BlockDiagMatrix, block_collapse
+from sympy.matrices.expressions import MatrixSymbol, ZeroMatrix, Identity
+from sympy.matrices import Matrix
+from sympy.core import symbols
+
+def _bm(a_shape=(2, 2), z_shape=(2, 2)):
+    a = MatrixSymbol("a", *a_shape)
+    z = ZeroMatrix(*z_shape)
+    return a, z, BlockMatrix([[a, z], [z, z]])
+
+def test_issue17624_basic_powers_and_blocks():
+    a, z, b = _bm()
+    # Single product
+    bb = block_collapse(b * b)
+    assert isinstance(bb, BlockMatrix)
+    assert bb.blocks.shape == (2, 2)
+    assert bb.blocks[0, 0] == a**2
+    assert bb.blocks[0, 1].is_ZeroMatrix
+    assert bb.blocks[1, 0].is_ZeroMatrix
+    assert bb.blocks[1, 1].is_ZeroMatrix
+
+    # Double product
+    bbb = block_collapse(b * b * b)
+    assert isinstance(bbb, BlockMatrix)
+    assert bbb.blocks.shape == (2, 2)
+    assert bbb.blocks[0, 0] == a**3
+    for i in range(2):
+        for j in range(2):
+            if (i, j) != (0, 0):
+                assert bbb.blocks[i, j].is_ZeroMatrix
+
+def test_issue17624_higher_powers_and_mixed_shapes():
+    # Work with symbols to avoid explicit multiplication side effects
+    n, m = symbols('n m', integer=True, positive=True)
+    a = MatrixSymbol('A', n, n)
+    z = ZeroMatrix(n, n)
+    b = BlockMatrix([[a, z], [z, z]])
+
+    # Several powers: check that block_collapse does not raise and structure is preserved
+    current = b
+    for k in range(2, 6):
+        current = block_collapse(current * b)
+        assert isinstance(current, BlockMatrix)
+        assert current.blocks.shape == (2, 2)
+        assert current.blocks[0, 0] == a**k
+        for i in range(2):
+            for j in range(2):
+                if (i, j) != (0, 0):
+                    assert current.blocks[i, j].is_ZeroMatrix
+
+def test_issue17624_addition_and_multiplication_interplay():
+    a, z, b = _bm()
+    # (b + b)*b = 2*b^2 with correct zero structure (matrix-only Add)
+    expr2 = block_collapse((b + b) * b)
+    assert expr2.blocks[0, 0] == 2 * a**2
+    for i in range(2):
+        for j in range(2):
+            if (i, j) != (0, 0):
+                assert expr2.blocks[i, j].is_ZeroMatrix
+
+def test_issue17624_with_blockdiag_and_identity():
+    n = 2
+    A = MatrixSymbol('A', n, n)
+    Z = ZeroMatrix(n, n)
+    X = BlockDiagMatrix(A, Z)
+    # X*X retains ZeroMatrix in bottom-right corner
+    XX = block_collapse(X * X)
+    assert isinstance(XX, BlockDiagMatrix)
+    assert XX.blocks[0, 0] == A*A
+    assert XX.blocks[1, 1].is_ZeroMatrix
+
+    # Adding an Identity compatible with the full size leaves zero block consistent
+    fullI = Identity(2*n)
+    Y = block_collapse(X + fullI)
+    assert Y.blocks[0, 0] == A + Identity(n)
+    assert Y.blocks[1, 1] == Identity(n)
+
+def test_issue17624_explicit_matrices_and_zeros():
+    # Use explicit matrices to ensure explicit zero blocks stay ZeroMatrix
+    A = Matrix([[1, 2], [3, 4]])
+    Z = ZeroMatrix(2, 2)
+    B = BlockMatrix([[A, Z], [Z, Z]])
+
+    # collapse product, ensure lower blocks are still explicit zeros with matrix properties
+    BB = block_collapse(B * B)
+    assert isinstance(BB, BlockMatrix)
+    assert BB.blocks[0, 0] == A**2
+    for i in range(2):
+        for j in range(2):
+            if (i, j) != (0, 0):
+                blk = BB.blocks[i, j]
+                # Zero blocks should act as matrices with shape
+                assert hasattr(blk, 'shape')
+                assert blk.shape == (2, 2)
+                assert blk.is_ZeroMatrix
diff --git a/sympy/matrices/expressions/tests/test_matadd_extended_zero.py b/sympy/matrices/expressions/tests/test_matadd_extended_zero.py
new file mode 100644
index 0000000000..d73eacac52
--- /dev/null
+++ b/sympy/matrices/expressions/tests/test_matadd_extended_zero.py
@@ -0,0 +1,71 @@
+from sympy.matrices.expressions import MatrixSymbol, MatAdd, MatMul
+from sympy.matrices.expressions.matexpr import GenericZeroMatrix, ZeroMatrix
+from sympy.matrices import eye, ImmutableMatrix
+from sympy.core import Add, Basic, S, symbols
+from sympy.utilities.pytest import XFAIL, raises
+
+X = MatrixSymbol('X', 2, 2)
+Y = MatrixSymbol('Y', 2, 2)
+
+def test_zero_matrix_add_basic_and_nested():
+    Z = ZeroMatrix(2, 2)
+    assert Add(Z, Z) == ZeroMatrix(2, 2)
+    assert Add(Z, Z, Z) == ZeroMatrix(2, 2)
+    # nested Add objects
+    expr = Add(Z, Add(Z, Z))
+    assert expr == ZeroMatrix(2, 2)
+
+def test_zero_matrix_with_matrix_addition_matadd_route():
+    Z = ZeroMatrix(2, 2)
+    A = eye(2)
+    # This goes through the MatrixExpr postprocessor and MatAdd
+    expr = Add(Z, A)
+    assert expr.is_Matrix
+    assert expr.shape == (2, 2)
+    # result should be the matrix A unchanged
+    assert expr == A
+
+    # Symmetry of arguments
+    expr2 = Add(A, Z)
+    assert expr2 == A
+
+def test_zero_matrix_with_multiple_matrices_and_scalars():
+    Z = ZeroMatrix(2, 2)
+    A = eye(2)
+    B = ImmutableMatrix([[1, 2], [3, 4]])
+
+    # Matrix-only part uses MatAdd; zeros should be dropped as identity
+    expr = Add(Z, A, B)
+    assert expr == A + B
+
+    # scalar + matrix + zero-matrix: scalar part should stay scalar Add,
+    # matrices handled by MatAdd via the postprocessor
+    expr2 = Add(1, Z, A)
+    # Currently, mixed scalar and matrix additions reduce to a scalar Add;
+    # we only assert the arguments contain both 1 and A in some order.
+    assert 1 in expr2.args
+    assert A in expr2.args
+
+def test_generic_zero_matrix_identity_and_shape():
+    g0 = GenericZeroMatrix()
+    assert g0 == MatAdd.identity
+    # MatAdd with identity and a matrix should simplify via doit()
+    expr = MatAdd(g0, X)
+    assert expr.doit() == X
+    assert expr.doit().shape == X.shape
+
+def test_matadd_doit_with_zero_and_generic_zero():
+    Z = ZeroMatrix(2, 2)
+    g0 = GenericZeroMatrix()
+    expr = MatAdd(Z, X, g0).doit()
+    # GenericZeroMatrix should drop out as identity; ZeroMatrix behaves as 0-matrix
+    assert expr == Z + X
+    # when there is only GenericZeroMatrix, doit returns GenericZeroMatrix
+    expr2 = MatAdd(g0).doit()
+    assert expr2 == g0
+
+@XFAIL
+def test_matrix_add_with_scalar_still_typeerror():
+    # This documents current (failing) behaviour: scalar and matrix in MatAdd.validate
+    Z = ZeroMatrix(2, 2)
+    raises(TypeError, lambda: Add(0, Z))

EOF_114329324912
: '>>>>> Start Test Output'
PYTHONWARNINGS='ignore::UserWarning,ignore::SyntaxWarning' bin/test -C --verbose sympy/matrices/expressions/tests/test_blockmatrix_extended_issue17624.py sympy/matrices/expressions/tests/test_matadd_extended_zero.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 58e78209c8577b9890e957b624466e5beed7eb08 sympy/matrices/expressions/tests/test_blockmatrix_extended_issue17624.py sympy/matrices/expressions/tests/test_matadd_extended_zero.py
