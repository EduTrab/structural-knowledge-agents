#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff ec9af606c6cfa515f946d74da9b51574f2f9b16f
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .[test]
git checkout ec9af606c6cfa515f946d74da9b51574f2f9b16f tests/test_ext_autodoc_mock_generics.py
git apply -v - <<'EOF_114329324912'
diff --git a/tests/test_ext_autodoc_mock_generics.py b/tests/test_ext_autodoc_mock_generics.py
new file mode 100644
index 000000000..b8b8e0a26
--- /dev/null
+++ b/tests/test_ext_autodoc_mock_generics.py
@@ -0,0 +1,186 @@
+"""
+    test_ext_autodoc_mock_generics
+    ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
+
+    Extended tests for autodoc mock to cover generics and parametrized types.
+
+    This suite verifies that _MockObject.__getitem__ accepts non-string keys
+    (e.g., TypeVar, typing constructs, tuples, slices, Ellipsis), does not
+    raise TypeError, supports subclassing from parametrized types, preserves
+    docstrings, and allows nested indexing with stable behavior.
+"""
+
+import sys
+import abc
+import pytest
+from typing import Any, Union, TypeVar
+
+from sphinx.ext.autodoc.mock import _MockObject, mock
+
+
+def test_parametrized_type_with_TypeVar_subclassing():
+    mock_obj = _MockObject()
+    T = TypeVar('T')
+
+    class SubClass(mock_obj.SomeClass[T]):
+        """docstring of SubClass"""
+
+        def method(self):
+            return "ok"
+
+    obj = SubClass()
+    # docstring preserved
+    assert SubClass.__doc__ == "docstring of SubClass"
+    # instance is created and behaves like subclass
+    assert isinstance(obj, SubClass)
+    assert obj.method() == "ok"
+    # other methods on mock still return mock-based subclass instances
+    assert isinstance(obj.other_method(), SubClass)
+    # repr of parametrized mock instance is a string and non-empty
+    inst = mock_obj.SomeClass[T]
+    s = repr(inst)
+    assert isinstance(s, str) and s
+
+
+def test_parametrized_type_with_Union_Any_and_TypeVar():
+    mock_obj = _MockObject()
+    T = TypeVar('T')
+    # Indexing with multiple keys produces a tuple key internally; ensure it works
+    inst = mock_obj.SomeClass[Union[int, str], Any, T]
+    assert isinstance(inst, _MockObject)
+
+    class SubClass2(mock_obj.SomeClass[Union[int, str], Any, T]):
+        """docstring of SubClass2"""
+
+    obj2 = SubClass2()
+    assert SubClass2.__doc__ == "docstring of SubClass2"
+    assert isinstance(obj2, SubClass2)
+
+
+def test_nested_indexing_chain_and_repr():
+    mock_obj = _MockObject()
+    T = TypeVar('T')
+
+    # Nested indexing with different kinds of keys should not error
+    chain = mock_obj.SomeClass[T][int][slice(0, 1, None)][...]
+    assert isinstance(chain, _MockObject)
+    # repr should be stable and string
+    s = repr(chain)
+    assert isinstance(s, str) and s
+
+
+def test_tuple_int_str_keys_in_getitem():
+    mock_obj = _MockObject()
+    T = TypeVar('T')
+
+    # Multiple comma-separated keys become a tuple key; ensure that works
+    inst = mock_obj.SomeClass[T, int, 'x']
+    assert isinstance(inst, _MockObject)
+
+    class SubClass3(mock_obj.SomeClass[T, int, 'x']):
+        """docstring of SubClass3"""
+
+    obj3 = SubClass3()
+    assert SubClass3.__doc__ == "docstring of SubClass3"
+    assert isinstance(obj3, SubClass3)
+
+
+def test_slice_and_ellipsis_keys_in_getitem_subclassing():
+    mock_obj = _MockObject()
+
+    class SubClass4(mock_obj.SomeClass[slice(1, 5, 2), ...]):
+        """docstring of SubClass4"""
+
+    obj4 = SubClass4()
+    assert SubClass4.__doc__ == "docstring of SubClass4"
+    assert isinstance(obj4, SubClass4)
+
+
+def test_nested_generic_subclassing_with_chain():
+    mock_obj = _MockObject()
+    T = TypeVar('T')
+
+    class NestedSubclass(mock_obj.SomeClass[int][str]):
+        """nested doc"""
+
+    o = NestedSubclass()
+    assert NestedSubclass.__doc__ == "nested doc"
+    assert isinstance(o, NestedSubclass)
+
+
+@pytest.mark.skipif(sys.version_info < (3, 7), reason='Only for py37 or above')
+def test_mro_entries_with_parametrized_mockobject():
+    mock_obj = _MockObject()
+    T = TypeVar('T')
+
+    class Base:
+        @abc.abstractmethod
+        def __init__(self):
+            pass
+
+    # Subclassing with another base ensures __mro_entries__ participates
+    class Derived(Base, mock_obj.SomeClass[T]):
+        """derived doc"""
+
+    d = Derived()
+    assert isinstance(d, Base)
+    assert isinstance(d, _MockObject)
+    # methods accessed on the mock should return the subclass type
+    assert isinstance(d.some_method(), Derived)
+
+
+def test_direct_instance_from_parametrized_mock_is_mockobject():
+    mock_obj = _MockObject()
+    U = TypeVar('U')
+
+    # Directly create instances from parametrized mocks; should be safe
+    inst = mock_obj.SomeClass[U]
+    assert isinstance(inst, _MockObject)
+
+    # Further attribute/method access on the parametrized instance should yield mock objects
+    assert isinstance(inst.attr1, _MockObject)
+    assert isinstance(inst.meth(), _MockObject)
+def test_repr_includes_str_of_key_values():
+    mock_obj = _MockObject()
+    T = TypeVar('T')
+
+    # TypeVar: repr should include 'T'
+    s1 = repr(mock_obj.SomeClass[T])
+    assert 'T' in s1
+
+    # Union: repr should include str(Union[int, str])
+    key_union = Union[int, str]
+    s2 = repr(mock_obj.SomeClass[key_union])
+    assert str(key_union) in s2
+
+    # Any: repr should include str(Any)
+    key_any = Any
+    s3 = repr(mock_obj.SomeClass[key_any])
+    assert str(key_any) in s3
+
+    # slice: repr should include 'slice(1, 5, 2)'
+    key_slice = slice(1, 5, 2)
+    s4 = repr(mock_obj.SomeClass[key_slice])
+    assert str(key_slice) in s4
+
+    # Ellipsis: repr should include 'Ellipsis'
+    s5 = repr(mock_obj.SomeClass[...])
+    assert str(...) in s5
+
+    # Custom object with custom __str__: repr should include 'KEYOBJ'
+    class KeyObj:
+        def __str__(self):
+            return "KEYOBJ"
+
+    s6 = repr(mock_obj.SomeClass[KeyObj()])
+    assert "KEYOBJ" in s6
+
+
+def test_repr_includes_tuple_key_str():
+    mock_obj = _MockObject()
+    T = TypeVar('T')
+
+    # Multiple keys passed become a tuple; repr should include components
+    key = (T, int, 'x')
+    s = repr(mock_obj.SomeClass[key])
+    assert 'T' in s and 'int' in s and 'x' in s

EOF_114329324912
: '>>>>> Start Test Output'
tox --current-env -epy39 -v -- tests/test_ext_autodoc_mock_generics.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout ec9af606c6cfa515f946d74da9b51574f2f9b16f tests/test_ext_autodoc_mock_generics.py
