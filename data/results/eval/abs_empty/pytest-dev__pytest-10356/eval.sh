#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff 3c1534944cbd34e8a41bc9e76818018fadefc9a1
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .
git checkout 3c1534944cbd34e8a41bc9e76818018fadefc9a1 tests/test_mark_mro_extended.py
git apply -v - <<'EOF_114329324912'
diff --git a/tests/test_mark_mro_extended.py b/tests/test_mark_mro_extended.py
new file mode 100644
index 000000000..21f214e36
--- /dev/null
+++ b/tests/test_mark_mro_extended.py
@@ -0,0 +1,211 @@
+import pytest
+from _pytest.mark.structures import get_unpacked_marks, store_mark
+
+
+def test_mark_mro_basic() -> None:
+    xfail = pytest.mark.xfail
+
+    @xfail("a")
+    class A:
+        pass
+
+    @xfail("b")
+    class B:
+        pass
+
+    @xfail("c")
+    class C(A, B):
+        pass
+
+    all_marks = get_unpacked_marks(C)
+    assert all_marks == [xfail("c").mark, xfail("a").mark, xfail("b").mark]
+    assert get_unpacked_marks(C, consider_mro=False) == [xfail("c").mark]
+
+
+def test_mark_mro_multi_level_order_and_consider_mro_false() -> None:
+    xfail = pytest.mark.xfail
+
+    @xfail("a")
+    class A:
+        pass
+
+    @xfail("b")
+    class B:
+        pass
+
+    @xfail("c")
+    class C(A, B):
+        pass
+
+    @xfail("d")
+    class D(C):
+        pass
+
+    assert get_unpacked_marks(D) == [
+        xfail("d").mark,
+        xfail("c").mark,
+        xfail("a").mark,
+        xfail("b").mark,
+    ]
+    assert get_unpacked_marks(D, consider_mro=False) == [xfail("d").mark]
+
+
+def test_mark_mro_base_order_flipped() -> None:
+    xfail = pytest.mark.xfail
+
+    @xfail("a")
+    class A:
+        pass
+
+    @xfail("b")
+    class B:
+        pass
+
+    @xfail("c")
+    class C(B, A):
+        pass
+
+    assert get_unpacked_marks(C) == [xfail("c").mark, xfail("b").mark, xfail("a").mark]
+
+
+def test_store_mark_does_not_duplicate_inherited() -> None:
+    xfail = pytest.mark.xfail
+    skip = pytest.mark.skip
+
+    @xfail("a")
+    class A:
+        pass
+
+    @skip("b")
+    class B:
+        pass
+
+    @xfail("c")
+    class C(A, B):
+        pass
+
+    # Append a new mark directly to C using store_mark; it should not include inherited marks.
+    store_mark(C, xfail("new").mark)
+
+    # Direct marks stored on C should be only its own, in order of assignment.
+    assert C.__dict__["pytestmark"] == [xfail("c").mark, xfail("new").mark]
+
+    # When considering MRO, inherited marks should be merged after direct marks.
+    assert get_unpacked_marks(C) == [
+        xfail("c").mark,
+        xfail("new").mark,
+        xfail("a").mark,
+        skip("b").mark,
+    ]
+
+
+def test_non_class_objects_function_marks() -> None:
+    xfail = pytest.mark.xfail
+    skip = pytest.mark.skip
+
+    @xfail("func")
+    def func():
+        pass
+
+    assert get_unpacked_marks(func) == [xfail("func").mark]
+
+    def g():
+        pass
+
+    # Assign a single mark object directly (not a list) to a non-class object.
+    g.pytestmark = skip("s")
+    assert get_unpacked_marks(g) == [skip("s").mark]
+
+
+def test_class_with_single_mark_attribute() -> None:
+    xfail = pytest.mark.xfail
+    skip = pytest.mark.skip
+
+    class A:
+        pass
+
+    # Assign a single mark object directly to the class (not a list).
+    A.pytestmark = xfail("a")
+
+    @skip("b")
+    class B(A):
+        pass
+
+    assert get_unpacked_marks(B) == [skip("b").mark, xfail("a").mark]
+    assert get_unpacked_marks(B, consider_mro=False) == [skip("b").mark]
+
+
+def test_metaclass_pytestmark_property_is_ignored_by_get_unpacked_marks() -> None:
+    # Define a metaclass that exposes a pytestmark property aggregating marks,
+    # similar to the original repro; get_unpacked_marks should ignore properties
+    # and read from __dict__ only for classes.
+    import itertools
+
+    class BaseMeta(type):
+        @property
+        def pytestmark(self):
+            return (
+                getattr(self, "_pytestmark", [])
+                + list(
+                    itertools.chain.from_iterable(
+                        getattr(x, "_pytestmark", []) for x in self.__mro__
+                    )
+                )
+            )
+
+        @pytestmark.setter
+        def pytestmark(self, value):
+            self._pytestmark = value
+
+    xfail = pytest.mark.xfail
+
+    class Base(metaclass=BaseMeta):
+        pass
+
+    @xfail("foo")
+    class Foo(Base):
+        pass
+
+    @xfail("bar")
+    class Bar(Base):
+        pass
+
+    @xfail("baz")
+    class TestDings(Foo, Bar):
+        pass
+
+    # The metaclass property should aggregate marks and expose them via the property;
+    # we only assert inclusion, not exact ordering.
+    aggregated = TestDings.pytestmark
+    names = [m.args[0] for m in aggregated]
+    assert {"baz", "foo", "bar"}.issubset(set(names))
+
+    # get_unpacked_marks should ignore the metaclass property and read __dict__ only,
+    # which means it finds no marks because the property intercepted assignment.
+    assert get_unpacked_marks(TestDings) == []
+    assert get_unpacked_marks(TestDings, consider_mro=False) == []
+
+
+def test_mro_with_base_having_single_mark_not_list() -> None:
+    # Mix list and single mark across bases to ensure normalization and MRO ordering.
+    xfail = pytest.mark.xfail
+    skip = pytest.mark.skip
+
+    class A:
+        pass
+
+    # Single mark on A
+    A.pytestmark = xfail("a")
+
+    @skip("b")
+    class B:
+        pass
+
+    @xfail("c")
+    class C(A, B):
+        pass
+
+    # Expect C mark first, then A (single mark), then B (list mark).
+    assert get_unpacked_marks(C) == [xfail("c").mark, xfail("a").mark, skip("b").mark]
+    # Direct-only should return only C's mark.
+    assert get_unpacked_marks(C, consider_mro=False) == [xfail("c").mark]

EOF_114329324912
: '>>>>> Start Test Output'
pytest -rA tests/test_mark_mro_extended.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 3c1534944cbd34e8a41bc9e76818018fadefc9a1 tests/test_mark_mro_extended.py
