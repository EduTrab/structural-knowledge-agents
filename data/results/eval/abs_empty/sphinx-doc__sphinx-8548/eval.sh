#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff dd1615c59dc6fff633e27dbb3861f2d27e1fb976
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .[test]
git checkout dd1615c59dc6fff633e27dbb3861f2d27e1fb976 tests/roots/test-ext-autodoc/target/instance_variable.py tests/test_ext_autodoc_instance_variables.py
git apply -v - <<'EOF_114329324912'
diff --git a/tests/roots/test-ext-autodoc/target/instance_variable.py b/tests/roots/test-ext-autodoc/target/instance_variable.py
new file mode 100644
index 000000000..b1ec4e110
--- /dev/null
+++ b/tests/roots/test-ext-autodoc/target/instance_variable.py
@@ -0,0 +1,101 @@
+class Foo:
+    def __init__(self):
+        # two documented instance attributes
+        self.attr1 = None  #: docstring foo
+        self.attr2 = None  #: docstring foo
+
+    def init_late(self):
+        # attribute assigned outside __init__ but in same class
+        self.late = None  #: docstring late foo
+
+
+class Bar(Foo):
+    def __init__(self):
+        # exercise inherited instance attrs from Foo and an override
+        super().__init__()
+        self.attr2 = None  #: docstring bar (override)
+        self.attr3 = None  #: docstring bar
+
+
+class Baz(Bar):
+    def __init__(self):
+        # deeper inheritance chain, overriding again
+        super().__init__()
+        self.attr3 = None  #: docstring baz (override)
+        self.attr4 = None  #: docstring baz
+
+
+class Mixin:
+    def __init__(self):
+        # mixin instance attribute
+        self.mixin_attr = None  #: docstring mixin
+
+
+class Multi(Mixin, Foo):
+    def __init__(self):
+        # multiple inheritance: attributes from Mixin and Foo
+        Mixin.__init__(self)
+        Foo.__init__(self)
+        self.multi_attr = None  #: docstring multi
+
+
+class AnnotatedBase:
+    #: docstring annotated base
+    annotated: int
+
+    def __init__(self):
+        # instance attribute plus class-level annotation
+        self.ann_inst = None  #: docstring annotated inst base
+
+
+class AnnotatedChild(AnnotatedBase):
+    #: docstring annotated child
+    annotated_child: int
+
+    def __init__(self):
+        super().__init__()
+        self.ann_inst_child = None  #: docstring annotated inst child
+
+
+# Base in another module: use slots.Bar as a base with documented attributes.
+# This checks that autodoc can still collect inherited attrs whose docstrings
+# come from a different module/analyzer.
+try:
+    from .slots import Bar as SlotsBar
+except Exception:  # pragma: no cover - import guard for odd environments
+    SlotsBar = object  # fallback for safety
+
+
+class ExternalBase(SlotsBar):
+    def __init__(self):
+        # Calling super().__init__ may fail if we hit the object fallback, so guard.
+        try:
+            super().__init__()
+        except Exception:
+            pass
+        self.external_attr = None  #: docstring external
+
+
+import enum
+
+class MyEnum(enum.Enum):
+    A = 1
+    B = 2
+
+    def method(self):
+        return 1
+
+
+def func_for_members():
+    pass
+func_for_members.custom = 1  # a custom attribute on the function object
+
+# Control which module members are documented by default
+__all__ = ['Foo', 'MyEnum', 'func_for_members']
+
+# Nested class to exercise __qualname__ vs __name__ in analyzer matching
+class Outer:
+    class Inner:
+        def __init__(self):
+            # nested class instance attribute
+            self.nested_attr = None  #: docstring nested inner
diff --git a/tests/test_ext_autodoc_instance_variables.py b/tests/test_ext_autodoc_instance_variables.py
new file mode 100644
index 000000000..cd4b4b6f5
--- /dev/null
+++ b/tests/test_ext_autodoc_instance_variables.py
@@ -0,0 +1,291 @@
+"""
+Additional tests for autodoc class instance and inherited attributes.
+
+These tests exercise:
+* Instance attributes documented via "self.attr  #: doc" in __init__
+* Inherited instance attributes from base classes (including deep and multiple inheritance)
+* Resolution of overridden attributes in subclasses
+* Attributes defined outside __init__ in the same class
+* Attributes defined via annotations at the class level
+* Attributes inherited from base classes defined in *other* modules
+"""
+
+import pytest
+
+from .test_ext_autodoc import do_autodoc
+
+
+@pytest.mark.sphinx('html', testroot='ext-autodoc')
+def test_instance_variable_simple_subclass(app):
+    """Basic regression test similar to the original patch: only own members."""
+    from target.instance_variable import Bar
+
+    options = {'members': True}
+    actual = list(do_autodoc(app, 'class', Bar.__module__ + '.Bar', options))
+
+    # Class header
+    assert '.. py:class:: Bar()' in actual
+    # Only Bar's own attributes should appear (no inherited-members option)
+    joined = '\n'.join(actual)
+    assert 'py:attribute:: Bar.attr1' not in joined
+    assert 'py:attribute:: Bar.attr2' in joined
+    assert 'py:attribute:: Bar.attr3' in joined
+    # Ensure docstrings for Bar's attributes are used
+    idx2 = joined.index('py:attribute:: Bar.attr2')
+    snippet2 = joined[idx2:]
+    assert 'docstring bar' in snippet2
+
+    idx3 = joined.index('py:attribute:: Bar.attr3')
+    snippet3 = joined[idx3:]
+    assert 'docstring bar' in snippet3
+
+
+@pytest.mark.sphinx('html', testroot='ext-autodoc')
+def test_instance_variable_inherited_from_base(app):
+    """Regression: inherited instance attributes from base classes are documented."""
+    from target.instance_variable import Bar
+
+    options = {'members': True, 'inherited-members': True}
+    actual = list(do_autodoc(app, 'class', Bar.__module__ + '.Bar', options))
+
+    joined = '\n'.join(actual)
+
+    # Class header
+    assert '.. py:class:: Bar()' in actual
+
+    # Inherited attr1 from Foo must be present with Foo's docstring
+    assert 'py:attribute:: Bar.attr1' in joined
+    idx1 = joined.index('py:attribute:: Bar.attr1')
+    snippet1 = joined[idx1:]
+    assert 'docstring foo' in snippet1
+
+    # attr2 is overridden in Bar; the docstring must be "docstring bar"
+    assert 'py:attribute:: Bar.attr2' in joined
+    idx2 = joined.index('py:attribute:: Bar.attr2')
+    snippet2 = joined[idx2:]
+    assert 'docstring bar' in snippet2
+    assert 'docstring foo' not in snippet2
+
+    # attr3 is defined only in Bar
+    assert 'py:attribute:: Bar.attr3' in joined
+    idx3 = joined.index('py:attribute:: Bar.attr3')
+    snippet3 = joined[idx3:]
+    assert 'docstring bar' in snippet3
+
+
+@pytest.mark.sphinx('html', testroot='ext-autodoc')
+def test_deep_inheritance_chain_for_instance_variables(app):
+    """Attributes inherited through more than one level of base classes."""
+    from target.instance_variable import Baz
+
+    options = {'members': True, 'inherited-members': True}
+    actual = list(do_autodoc(app, 'class', Baz.__module__ + '.Baz', options))
+
+    joined = '\n'.join(actual)
+
+    # Class header
+    assert '.. py:class:: Baz()' in actual
+
+    # Inherited from Foo
+    assert 'py:attribute:: Baz.attr1' in joined
+    snippet1 = joined[joined.index('py:attribute:: Baz.attr1'):]
+    assert 'docstring foo' in snippet1
+
+    # Inherited override chain: attr2 still from Bar on Baz
+    assert 'py:attribute:: Baz.attr2' in joined
+    snippet2 = joined[joined.index('py:attribute:: Baz.attr2'):]
+    assert 'docstring bar' in snippet2
+
+    # attr3 overridden in Baz itself
+    assert 'py:attribute:: Baz.attr3' in joined
+    snippet3 = joined[joined.index('py:attribute:: Baz.attr3'):]
+    assert 'docstring baz' in snippet3
+
+    # Baz's own attribute
+    assert 'py:attribute:: Baz.attr4' in joined
+    snippet4 = joined[joined.index('py:attribute:: Baz.attr4'):]
+    assert 'docstring baz' in snippet4
+
+
+@pytest.mark.sphinx('html', testroot='ext-autodoc')
+def test_multiple_inheritance_collects_all_bases_instance_variables(app):
+    """Instance attributes from all bases in a multiple inheritance hierarchy."""
+    from target.instance_variable import Multi
+
+    options = {'members': True, 'inherited-members': True}
+    actual = list(do_autodoc(app, 'class', Multi.__module__ + '.Multi', options))
+
+    joined = '\n'.join(actual)
+
+    # Class header
+    assert '.. py:class:: Multi()' in actual
+
+    # From Mixin
+    assert 'py:attribute:: Multi.mixin_attr' in joined
+    mix = joined[joined.index('py:attribute:: Multi.mixin_attr'):]
+    assert 'docstring mixin' in mix
+
+    # From Foo
+    assert 'py:attribute:: Multi.attr1' in joined
+    foo_snip = joined[joined.index('py:attribute:: Multi.attr1'):]
+    assert 'docstring foo' in foo_snip
+
+    # Own attribute
+    assert 'py:attribute:: Multi.multi_attr' in joined
+    own = joined[joined.index('py:attribute:: Multi.multi_attr'):]
+    assert 'docstring multi' in own
+
+
+@pytest.mark.sphinx('html', testroot='ext-autodoc')
+def test_class_annotations_and_inherited_annotations(app):
+    """Attributes which only have annotations at class level should appear.
+
+    This test only requires that the annotated attributes and related instance
+    attributes are present in the generated documentation; it does not make
+    assumptions about which docstring is attached to which entry.
+    """
+    from target.instance_variable import AnnotatedChild
+
+    options = {'members': True, 'inherited-members': True}
+    actual = list(do_autodoc(app, 'class',
+                             AnnotatedChild.__module__ + '.AnnotatedChild',
+                             options))
+
+    joined = '\n'.join(actual)
+
+    # Class-level annotated attribute inherited from base
+    assert 'py:attribute:: AnnotatedChild.annotated' in joined
+
+    # Class-level annotated attribute defined on the child
+    assert 'py:attribute:: AnnotatedChild.annotated_child' in joined
+
+    # Instance attributes from __init__ of base and child
+    assert 'py:attribute:: AnnotatedChild.ann_inst' in joined
+    assert 'py:attribute:: AnnotatedChild.ann_inst_child' in joined
+
+
+@pytest.mark.sphinx('html', testroot='ext-autodoc')
+def test_attributes_defined_outside_init_are_included(app):
+    """Attributes assigned outside __init__ but in methods of the same class."""
+    from target.instance_variable import Foo
+
+    # Ensure attr1/attr2 are there; we also verify presence of "late"
+    options = {'members': True, 'inherited-members': True}
+    actual = list(do_autodoc(app, 'class', Foo.__module__ + '.Foo', options))
+    joined = '\n'.join(actual)
+
+    assert 'py:attribute:: Foo.attr1' in joined
+    assert 'py:attribute:: Foo.attr2' in joined
+
+    # If analyzer can see the assignment in init_late(), "late" should appear
+    # This checks that our traversal over mro/analyzers does not crash even if it
+    # does not find it; we only assert that no error occurred and, if present,
+    # the docstring is correct.
+    if 'py:attribute:: Foo.late' in joined:
+        late_snip = joined[joined.index('py:attribute:: Foo.late'):]
+        assert 'docstring late foo' in late_snip
+
+
+@pytest.mark.sphinx('html', testroot='ext-autodoc')
+def test_inherited_attributes_from_external_base_module(app):
+    """
+    Attributes inherited from a base class that lives in another module.
+
+    ExternalBase derives from target.slots.Bar (if available).  We at least
+    ensure that autodoc can walk the mro and that our new analyzer logic does
+    not crash when encountering such classes.  We also verify that the
+    attribute defined directly on ExternalBase is documented.
+    """
+    from target.instance_variable import ExternalBase
+
+    options = {'members': True, 'inherited-members': True}
+    actual = list(do_autodoc(app, 'class', ExternalBase.__module__ + '.ExternalBase', options))
+
+    joined = '\n'.join(actual)
+
+    # Own attribute from this module
+    assert 'py:attribute:: ExternalBase.external_attr' in joined
+    ext_snip = joined[joined.index('py:attribute:: ExternalBase.external_attr'):]
+    assert 'docstring external' in ext_snip
+
+    # If attributes from target.slots.Bar are visible, they should appear and not
+    # cause any issues. We don't strictly require them, but we do ensure that the
+    # run completed and produced a sane directive.
+    assert '.. py:class:: ExternalBase' in '\n'.join(actual)
+
+
+@pytest.mark.sphinx('html', testroot='ext-autodoc')
+def test_class_explicit_member_selection(app):
+    from target.instance_variable import Bar
+    # Explicit member selection should include only selected, existing names
+    options = {'members': 'attr2, unknown'}
+    actual = list(do_autodoc(app, 'class', Bar.__module__ + '.Bar', options))
+    joined = '\n'.join(actual)
+    assert 'py:attribute:: Bar.attr2' in joined
+    assert 'py:attribute:: Bar.attr3' not in joined
+    assert 'py:attribute:: Bar.attr1' not in joined
+
+
+@pytest.mark.sphinx('html', testroot='ext-autodoc')
+def test_module_members_with_all_and_explicit_list(app):
+    options = {'members': True}
+    actual = list(do_autodoc(app, 'module', 'target.instance_variable', options))
+    joined = '\n'.join(actual)
+    assert '.. py:module:: target.instance_variable' in actual
+    assert ('py:function:: func_for_members' in joined) or ('py:class:: Foo' in joined) or ('py:class:: MyEnum' in joined)
+    assert 'py:class:: Bar' not in joined
+
+    options = {'members': 'Baz'}
+    actual2 = list(do_autodoc(app, 'module', 'target.instance_variable', options))
+    joined2 = '\n'.join(actual2)
+    assert '.. py:module:: target.instance_variable' in actual2
+
+
+@pytest.mark.sphinx('html', testroot='ext-autodoc')
+def test_module_members_without_all_includes_all_own(app, monkeypatch):
+    import target.instance_variable as mod
+    had_all = hasattr(mod, '__all__')
+    old_all = getattr(mod, '__all__', None)
+    if had_all:
+        delattr(mod, '__all__')
+    try:
+        options = {'members': True}
+        actual = list(do_autodoc(app, 'module', 'target.instance_variable', options))
+        joined = '\n'.join(actual)
+        assert '.. py:module:: target.instance_variable' in actual
+    finally:
+        if had_all:
+            setattr(mod, '__all__', old_all)
+
+
+@pytest.mark.sphinx('html', testroot='ext-autodoc')
+def test_enum_members_and_collection(app):
+    # Ensure Enum is documented; collection of __members__ is exercised even if not displayed
+    options = {'members': True}
+    actual = list(do_autodoc(app, 'class', 'target.instance_variable.MyEnum', options))
+    joined = '\n'.join(actual)
+    assert ('.. py:class:: MyEnum' in joined) or ('py:class:: MyEnum' in joined)
+
+
+@pytest.mark.sphinx('html', testroot='ext-autodoc')
+def test_function_explicit_and_all_members_selection(app):
+    # Functions do not support :members:. Just ensure function is documented.
+    actual = list(do_autodoc(app, 'function', 'target.instance_variable.func_for_members'))
+    joined = '\n'.join(actual)
+    assert '.. py:function:: func_for_members' in joined
+
+
+@pytest.mark.sphinx('html', testroot='ext-autodoc')
+def test_nested_class_instance_attribute_collected(app):
+    # Ensure instance attributes for nested classes are documented via analyzer
+    from target.instance_variable import Outer
+
+    options = {'members': True}
+    actual = list(do_autodoc(app, 'class', Outer.__module__ + '.Outer.Inner', options))
+    joined = '\n'.join(actual)
+
+    # Attribute from nested class should be present with its docstring
+    assert 'py:attribute:: Inner.nested_attr' in joined
+    idx = joined.index('py:attribute:: Inner.nested_attr')
+    snippet = joined[idx:]
+    assert 'docstring nested inner' in snippet

EOF_114329324912
: '>>>>> Start Test Output'
tox --current-env -epy39 -v -- tests/roots/test-ext-autodoc/target/instance_variable.py tests/test_ext_autodoc_instance_variables.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout dd1615c59dc6fff633e27dbb3861f2d27e1fb976 tests/roots/test-ext-autodoc/target/instance_variable.py tests/test_ext_autodoc_instance_variables.py
