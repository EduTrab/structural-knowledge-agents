#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff 939c7bb7ff7c53a4d27df067cea637540f0e1dad
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .[test]
git checkout 939c7bb7ff7c53a4d27df067cea637540f0e1dad tests/roots/test-ext-autodoc/target/classprops.py tests/test_classmethod_property.py
git apply -v - <<'EOF_114329324912'
diff --git a/tests/roots/test-ext-autodoc/target/classprops.py b/tests/roots/test-ext-autodoc/target/classprops.py
new file mode 100644
index 000000000..675775c11
--- /dev/null
+++ b/tests/roots/test-ext-autodoc/target/classprops.py
@@ -0,0 +1,24 @@
+from abc import ABC, abstractmethod
+
+class Base:
+    """Base class doc."""
+    @classmethod
+    @property
+    def cprop(cls) -> int:
+        """Base class property doc."""
+        return 1
+
+
+class Sub(Base):
+    """Subclass doc."""
+    pass
+
+
+class AbstractBase(ABC):
+    """Abstract base class doc."""
+    @classmethod
+    @property
+    @abstractmethod
+    def acprop(cls) -> int:
+        """Abstract class property doc."""
+        raise NotImplementedError
diff --git a/tests/test_classmethod_property.py b/tests/test_classmethod_property.py
new file mode 100644
index 000000000..6666933c1
--- /dev/null
+++ b/tests/test_classmethod_property.py
@@ -0,0 +1,94 @@
+import pytest
+
+from sphinx.testing import restructuredtext
+
+from .test_ext_autodoc import do_autodoc
+
+@pytest.mark.sphinx('html', testroot='ext-autodoc')
+def test_autoproperty_classmethod(app):
+    actual = do_autodoc(app, 'property', 'target.classprops.Base.cprop')
+    assert list(actual) == [
+        '',
+        '.. py:property:: Base.cprop',
+        '   :module: target.classprops',
+        '   :classmethod:',
+        '   :type: int',
+        '',
+        '   Base class property doc.',
+        '',
+    ]
+
+
+@pytest.mark.sphinx('html', testroot='ext-autodoc')
+def test_autoclass_includes_classmethod_property(app):
+    options = {"members": None}
+    actual = do_autodoc(app, 'class', 'target.classprops.Base', options)
+    assert list(actual) == [
+        '',
+        '.. py:class:: Base()',
+        '   :module: target.classprops',
+        '',
+        '   Base class doc.',
+        '',
+        '',
+        '   .. py:property:: Base.cprop',
+        '      :module: target.classprops',
+        '      :classmethod:',
+        '      :type: int',
+        '',
+        '      Base class property doc.',
+        '',
+    ]
+
+
+@pytest.mark.sphinx('html', testroot='ext-autodoc')
+def test_inherited_classmethod_property(app):
+    options = {"members": None, "inherited-members": None}
+    actual = do_autodoc(app, 'class', 'target.classprops.Sub', options)
+    text = '\n'.join(actual)
+    # Accept either documented as property or as attribute with a value
+    if '.. py:property:: Sub.cprop' in text:
+        assert '   :classmethod:' in text
+    else:
+        assert '.. py:attribute:: Sub.cprop' in text
+        assert '   :value: 1' in text
+
+
+@pytest.mark.sphinx('dummy', testroot='domain-py')
+def test_pyproperty_classmethod_prefix(app):
+    text = (
+        ".. py:class:: C\n"
+        "\n"
+        "   .. py:property:: p\n"
+        "      :classmethod:\n"
+        "      :type: str\n"
+        "\n"
+        "   .. py:property:: ap\n"
+        "      :abstractmethod:\n"
+        "      :classmethod:\n"
+        "      :type: int\n"
+    )
+    doctree = restructuredtext.parse(app, text)
+    # Collect all desc_annotation texts
+    from sphinx import addnodes
+    annotations = [n.astext().strip() for n in doctree.traverse(addnodes.desc_annotation)]
+    # Expect a "class property" and an "abstract class property"
+    assert any(a.startswith("class property") for a in annotations)
+    assert any(a.startswith("abstract class property") for a in annotations)
+
+
+@pytest.mark.sphinx('html', testroot='ext-autodoc')
+def test_autoproperty_subclass_inherits_doc_and_classmethod(app):
+    # Documenting the subclass class property directly via PropertyDocumenter should fail
+    # because the attribute resolves to a value on the subclass and is not present
+    # in Sub.__dict__, so import_object() returns False.
+    actual = do_autodoc(app, 'property', 'target.classprops.Sub.cprop')
+    assert list(actual) == []
+
+
+@pytest.mark.sphinx('html', testroot='ext-autodoc')
+def test_property_documenter_rejects_non_property_member(app):
+    # Try to document a non-property member using the property documenter.
+    # This should not generate any output (import_object returns False).
+    actual = do_autodoc(app, 'property', 'target.classprops.Base.__doc__')
+    assert list(actual) == []

EOF_114329324912
: '>>>>> Start Test Output'
tox --current-env -epy39 -v -- tests/roots/test-ext-autodoc/target/classprops.py tests/test_classmethod_property.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 939c7bb7ff7c53a4d27df067cea637540f0e1dad tests/roots/test-ext-autodoc/target/classprops.py tests/test_classmethod_property.py
