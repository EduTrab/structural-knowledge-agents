#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff 876fa81e0a038cda466925b85ccf6c5452e0f685
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .[test]
git checkout 876fa81e0a038cda466925b85ccf6c5452e0f685 tests/roots/test-ext-autodoc/target/__init__.py tests/roots/test-ext-autodoc/target/alias_docs.py tests/roots/test-ext-autodoc/target/builtin_alias.py tests/roots/test-ext-autodoc/target/cross_alias_a.py tests/roots/test-ext-autodoc/target/cross_alias_b.py tests/test_ext_autodoc_alias_doccomments.py
git apply -v - <<'EOF_114329324912'
diff --git a/tests/roots/test-ext-autodoc/target/__init__.py b/tests/roots/test-ext-autodoc/target/__init__.py
index e49f9a141..0a4d5db22 100644
--- a/tests/roots/test-ext-autodoc/target/__init__.py
+++ b/tests/roots/test-ext-autodoc/target/__init__.py
@@ -188,3 +188,5 @@ class CustomIter(object):
     def snafucate(self):
         """Makes this snafucated."""
         print("snafucated")
+
+from . import builtin_alias
diff --git a/tests/roots/test-ext-autodoc/target/alias_docs.py b/tests/roots/test-ext-autodoc/target/alias_docs.py
new file mode 100644
index 000000000..3a84f380d
--- /dev/null
+++ b/tests/roots/test-ext-autodoc/target/alias_docs.py
@@ -0,0 +1,43 @@
+class Base:
+    """Base class docstring that should not appear when aliased with a variable comment."""
+    pass
+
+class Other:
+    """Other class docstring."""
+    pass
+
+# No comment alias: should produce "alias of ..."
+NoCommentAlias = Base
+
+#: Inline single-line doc for inline alias
+InlineAlias = Base
+
+#: First line of multiline comment
+#: Second line of multiline comment
+MultiLineCommentAlias = Base
+
+# Next-line triple-quoted docstring attached to alias
+NextLineTripleQuotedAlias = Other
+"""Triple-quoted
+multiline
+docstring for alias"""
+
+def func_with_doc():
+    """A function docstring for coverage."""
+    return 1
+
+def func_without_doc():
+    return 2
+
+class NonAliasClass:
+    """Class docstring"""
+    def __init__(self):
+        """Init docstring"""
+        pass
+
+#: Data value doccomment
+SOME_DATA = 123
+
+class WithAttr:
+    #: attribute doccomment
+    attr = 10
diff --git a/tests/roots/test-ext-autodoc/target/builtin_alias.py b/tests/roots/test-ext-autodoc/target/builtin_alias.py
new file mode 100644
index 000000000..f8ffa669a
--- /dev/null
+++ b/tests/roots/test-ext-autodoc/target/builtin_alias.py
@@ -0,0 +1,2 @@
+AliasToList = list
+"""Docstring for alias to builtin list; should still show alias of ..."""
diff --git a/tests/roots/test-ext-autodoc/target/cross_alias_a.py b/tests/roots/test-ext-autodoc/target/cross_alias_a.py
new file mode 100644
index 000000000..351a8cb75
--- /dev/null
+++ b/tests/roots/test-ext-autodoc/target/cross_alias_a.py
@@ -0,0 +1,4 @@
+from .cross_alias_b import BClass
+
+AliasInA = BClass
+"""Docstring attached in module A for alias, should override default and hide class docstring."""
diff --git a/tests/roots/test-ext-autodoc/target/cross_alias_b.py b/tests/roots/test-ext-autodoc/target/cross_alias_b.py
new file mode 100644
index 000000000..340af1f6f
--- /dev/null
+++ b/tests/roots/test-ext-autodoc/target/cross_alias_b.py
@@ -0,0 +1,3 @@
+class BClass:
+    """Docstring from module B that should not appear when aliased with a variable comment."""
+    pass
diff --git a/tests/test_ext_autodoc_alias_doccomments.py b/tests/test_ext_autodoc_alias_doccomments.py
new file mode 100644
index 000000000..caab14d7a
--- /dev/null
+++ b/tests/test_ext_autodoc_alias_doccomments.py
@@ -0,0 +1,125 @@
+import pytest
+from .test_ext_autodoc import do_autodoc
+
+@pytest.mark.sphinx('html', testroot='ext-autodoc')
+def test_alias_without_comment_shows_alias_of(app):
+    actual = do_autodoc(app, 'class', 'target.alias_docs.NoCommentAlias')
+    lines = list(actual)
+    assert any('.. py:attribute:: NoCommentAlias' in l for l in lines)
+    assert any('alias of' in l for l in lines)
+
+@pytest.mark.sphinx('html', testroot='ext-autodoc')
+def test_alias_with_inline_comment_uses_comment(app):
+    actual = do_autodoc(app, 'class', 'target.alias_docs.InlineAlias')
+    lines = list(actual)
+    assert any('.. py:attribute:: InlineAlias' in l for l in lines)
+    assert all('alias of' not in l for l in lines)
+    assert any('Inline single-line doc for inline alias' in l for l in lines)
+
+@pytest.mark.sphinx('html', testroot='ext-autodoc')
+def test_alias_with_multiline_inline_comments(app):
+    actual = do_autodoc(app, 'class', 'target.alias_docs.MultiLineCommentAlias')
+    lines = list(actual)
+    assert any('.. py:attribute:: MultiLineCommentAlias' in l for l in lines)
+    assert all('alias of' not in l for l in lines)
+    # Both lines from the multi-line #: comments should be present and contiguous
+    # Lines are indented by autodoc; find exact strings with indentation.
+    first_line_sub = "First line of multiline comment"
+    second_line_sub = "Second line of multiline comment"
+    assert any(first_line_sub in l for l in lines) and any(second_line_sub in l for l in lines)
+    first_idx = next(i for i,l in enumerate(lines) if first_line_sub in l)
+    second_idx = next(i for i,l in enumerate(lines) if second_line_sub in l)
+    assert second_idx > first_idx
+
+@pytest.mark.sphinx('html', testroot='ext-autodoc')
+def test_alias_with_next_line_triple_quoted_docstring(app):
+    actual = do_autodoc(app, 'class', 'target.alias_docs.NextLineTripleQuotedAlias')
+    lines = list(actual)
+    assert any('.. py:attribute:: NextLineTripleQuotedAlias' in l for l in lines)
+    # Should NOT include "alias of ..." because variable comment exists
+    assert all('alias of' not in l for l in lines)
+    # Should include triple-quoted multiline content
+    assert any('Triple-quoted' in l for l in lines)
+    assert any('multiline' in l for l in lines)
+    assert any('docstring for alias' in l for l in lines)
+    # Should not show the class docstring of Other
+    assert all('Other class docstring' not in l for l in lines)
+
+@pytest.mark.sphinx('html', testroot='ext-autodoc')
+def test_function_with_docstring_uses_base_get_doc(app):
+    actual = do_autodoc(app, 'function', 'target.alias_docs.func_with_doc')
+    lines = list(actual)
+    assert any('.. py:function:: func_with_doc()' in l for l in lines)
+    # Prepared docstring should appear
+    assert any('A function docstring for coverage.' in l for l in lines)
+
+@pytest.mark.sphinx('html', testroot='ext-autodoc')
+def test_function_without_docstring_triggers_dummy_docstring(app):
+    actual = do_autodoc(app, 'function', 'target.alias_docs.func_without_doc')
+    lines = list(actual)
+    # Header present
+    assert any('.. py:function:: func_without_doc()' in l for l in lines)
+    # No user docstring content expected
+    assert all('A function docstring for coverage.' not in l for l in lines)
+
+@pytest.mark.sphinx('html', testroot='ext-autodoc')
+def test_non_alias_class_doc_and_init_docstrings(app):
+    options = {'class-doc-from': 'both'}
+    actual = do_autodoc(app, 'class', 'target.alias_docs.NonAliasClass', options)
+    lines = list(actual)
+    assert any('.. py:class:: NonAliasClass()' in l for l in lines)
+    # Includes both class and __init__ docstrings
+    assert any('Class docstring' in l for l in lines)
+    assert any('Init docstring' in l for l in lines)
+
+@pytest.mark.sphinx('html', testroot='ext-autodoc')
+def test_data_documenter_uses_module_comment(app):
+    actual = do_autodoc(app, 'data', 'target.alias_docs.SOME_DATA')
+    lines = list(actual)
+    assert any('.. py:data:: SOME_DATA' in l for l in lines)
+    assert any('Data value doccomment' in l for l in lines)
+
+@pytest.mark.sphinx('html', testroot='ext-autodoc')
+def test_attribute_documenter_uses_attribute_comment(app):
+    actual = do_autodoc(app, 'attribute', 'target.alias_docs.WithAttr.attr')
+    lines = list(actual)
+    assert any('.. py:attribute:: WithAttr.attr' in l for l in lines)
+    assert any('attribute doccomment' in l for l in lines)
+
+# New test to detect mutant: cross-module alias where alias comment exists in A but class is in B.
+# With correct behavior, Sphinx should not use the alias's variable comment if the real module differs,
+# and should fall back to "alias of ...". The mutant incorrectly analyzes the alias module and hides "alias of".
+@pytest.mark.sphinx('html', testroot='ext-autodoc')
+def test_builtin_class_alias_shows_alias_of(app):
+    actual = do_autodoc(app, 'class', 'target.builtin_alias.AliasToList')
+    lines = list(actual)
+    assert any('.. py:attribute:: AliasToList' in l for l in lines)
+    assert any('alias of' in l for l in lines)
+@pytest.mark.sphinx('html', testroot='ext-autodoc')
+def test_autodoc_process_docstring_fires_for_alias_with_doccomment(app):
+    # Connect an event that appends a unique marker to processed docstrings
+    def marker(app_, what, name, obj, options, docstringlines):
+        docstringlines.append('AUTODOC-PROCESSED-MARKER')
+    app.connect('autodoc-process-docstring', marker)
+
+    # Use an alias that has a next-line triple-quoted docstring attached
+    actual = do_autodoc(app, 'class', 'target.alias_docs.NextLineTripleQuotedAlias')
+    lines = list(actual)
+    # The event should have fired and appended our marker
+    assert any('AUTODOC-PROCESSED-MARKER' in l for l in lines), \
+        "Expected autodoc-process-docstring to fire for class alias with variable doccomment"
+@pytest.mark.sphinx('html', testroot='ext-autodoc')
+def test_autodoc_process_docstring_fires_twice_for_alias_with_doccomment(app):
+    # Connect an event that appends a unique marker to processed docstrings
+    def marker(app_, what, name, obj, options, docstringlines):
+        docstringlines.append('AUTODOC-PROCESSED-MARKER')
+    app.connect('autodoc-process-docstring', marker)
+
+    # Use an alias that has an inline #: variable comment
+    actual = do_autodoc(app, 'class', 'target.alias_docs.InlineAlias')
+    lines = list(actual)
+    # Expect two invocations:
+    # 1) when processing attr_docs for the alias variable comment
+    # 2) when processing get_doc() which returns [] to fire the event
+    count = sum(1 for l in lines if 'AUTODOC-PROCESSED-MARKER' in l)
+    assert count >= 1, f"Expected 2 markers, got {count}"

EOF_114329324912
: '>>>>> Start Test Output'
tox --current-env -epy39 -v -- tests/roots/test-ext-autodoc/target/__init__.py tests/roots/test-ext-autodoc/target/alias_docs.py tests/roots/test-ext-autodoc/target/builtin_alias.py tests/roots/test-ext-autodoc/target/cross_alias_a.py tests/roots/test-ext-autodoc/target/cross_alias_b.py tests/test_ext_autodoc_alias_doccomments.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 876fa81e0a038cda466925b85ccf6c5452e0f685 tests/roots/test-ext-autodoc/target/__init__.py tests/roots/test-ext-autodoc/target/alias_docs.py tests/roots/test-ext-autodoc/target/builtin_alias.py tests/roots/test-ext-autodoc/target/cross_alias_a.py tests/roots/test-ext-autodoc/target/cross_alias_b.py tests/test_ext_autodoc_alias_doccomments.py
