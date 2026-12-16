#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff 6c38f68dae221e8cfc70c137974b8b88bd3baaab
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .[test]
git checkout 6c38f68dae221e8cfc70c137974b8b88bd3baaab tests/test_domain_py_literal_extra.py
git apply -v - <<'EOF_114329324912'
diff --git a/tests/test_domain_py_literal_extra.py b/tests/test_domain_py_literal_extra.py
new file mode 100644
index 000000000..1744c8dfb
--- /dev/null
+++ b/tests/test_domain_py_literal_extra.py
@@ -0,0 +1,105 @@
+import sys
+import pytest
+from sphinx.addnodes import desc_sig_punctuation, pending_xref
+from sphinx.domains.python import _parse_annotation
+from sphinx.testing.util import assert_node
+
+@pytest.mark.skipif(sys.version_info < (3, 8), reason='python 3.8+ is required.')
+def test_parse_annotation_typing_Literal_mixed(app):
+    doctree = _parse_annotation("typing.Literal[0, 1, 'abc', b'xyz']", app.env)
+    assert_node(doctree, ([pending_xref, "typing.Literal"],
+                          [desc_sig_punctuation, "["],
+                          "0",
+                          [desc_sig_punctuation, ", "],
+                          "1",
+                          [desc_sig_punctuation, ", "],
+                          "'abc'",
+                          [desc_sig_punctuation, ", "],
+                          "b'xyz'",
+                          [desc_sig_punctuation, "]"]))
+
+@pytest.mark.skipif(sys.version_info < (3, 8), reason='python 3.8+ is required.')
+def test_parse_annotation_Literal_with_None_and_bool(app):
+    doctree = _parse_annotation("Literal[None, True, False]", app.env)
+    assert_node(doctree, ([pending_xref, "Literal"],
+                          [desc_sig_punctuation, "["],
+                          "None",
+                          [desc_sig_punctuation, ", "],
+                          "True",
+                          [desc_sig_punctuation, ", "],
+                          "False",
+                          [desc_sig_punctuation, "]"]))
+
+@pytest.mark.skipif(sys.version_info < (3, 8), reason='python 3.8+ is required.')
+def test_parse_annotation_Literal_with_ellipsis(app):
+    doctree = _parse_annotation("Literal[...]", app.env)
+    assert_node(doctree, ([pending_xref, "Literal"],
+                          [desc_sig_punctuation, "["],
+                          [desc_sig_punctuation, "..."],
+                          [desc_sig_punctuation, "]"]))
+
+@pytest.mark.skipif(sys.version_info < (3, 8), reason='python 3.8+ is required.')
+def test_parse_annotation_nested_Literal_inside_List(app):
+    doctree = _parse_annotation("List[Literal[1, 'a']]", app.env)
+    assert_node(doctree, ([pending_xref, "List"],
+                          [desc_sig_punctuation, "["],
+                          [pending_xref, "Literal"],
+                          [desc_sig_punctuation, "["],
+                          "1",
+                          [desc_sig_punctuation, ", "],
+                          "'a'",
+                          [desc_sig_punctuation, "]"],
+                          [desc_sig_punctuation, "]"]))
+
+@pytest.mark.skipif(sys.version_info < (3, 8), reason='python 3.8+ is required.')
+def test_parse_annotation_Literal_empty_string(app):
+    doctree = _parse_annotation("Literal['']", app.env)
+    assert_node(doctree, ([pending_xref, "Literal"],
+                          [desc_sig_punctuation, "["],
+                          "''",
+                          [desc_sig_punctuation, "]"]))
+@pytest.mark.skipif(sys.version_info < (3, 8), reason='python 3.8+ is required.')
+def test_parse_annotation_Literal_with_bitwise_or_binop(app):
+    # Ensure BinOp (with BitOr) inside Literal is parsed and does not create xrefs for literals
+    doctree = _parse_annotation("Literal[1 | 2]", app.env)
+    assert_node(doctree, ([pending_xref, "Literal"],
+                          [desc_sig_punctuation, "["],
+                          "1",
+                          " ",
+                          [desc_sig_punctuation, "|"],
+                          " ",
+                          "2",
+                          [desc_sig_punctuation, "]"]))
+
+@pytest.mark.skipif(sys.version_info < (3, 8), reason='python 3.8+ is required.')
+def test_parse_annotation_Callable_with_list_arglist(app):
+    # Ensure ast.List handling inside Callable[[...], ...] is covered
+    doctree = _parse_annotation("Callable[[int, str], int]", app.env)
+    assert_node(doctree, ([pending_xref, "Callable"],
+                          [desc_sig_punctuation, "["],
+                          [desc_sig_punctuation, "["],
+                          [pending_xref, "int"],
+                          [desc_sig_punctuation, ", "],
+                          [pending_xref, "str"],
+                          [desc_sig_punctuation, "]"],
+                          [desc_sig_punctuation, ", "],
+                          [pending_xref, "int"],
+                          [desc_sig_punctuation, "]"]))
+
+@pytest.mark.skipif(sys.version_info < (3, 8), reason='python 3.8+ is required.')
+def test_parse_annotation_Literal_with_empty_tuple(app):
+    # Ensure empty tuple '()' inside Literal is represented with parentheses punctuations
+    doctree = _parse_annotation("Literal[()]", app.env)
+    assert_node(doctree, ([pending_xref, "Literal"],
+                          [desc_sig_punctuation, "["],
+                          [desc_sig_punctuation, "("],
+                          [desc_sig_punctuation, ")"],
+                          [desc_sig_punctuation, "]"]))
+@pytest.mark.skipif(sys.version_info < (3, 8), reason='python 3.8+ is required.')
+def test_parse_annotation_List_with_bool_constant_outside_Literal(app):
+    # Outside of Literal, constants like True should be converted to pending_xref
+    doctree = _parse_annotation("List[True]", app.env)
+    assert_node(doctree, ([pending_xref, "List"],
+                          [desc_sig_punctuation, "["],
+                          [pending_xref, "True"],
+                          [desc_sig_punctuation, "]"]))

EOF_114329324912
: '>>>>> Start Test Output'
tox --current-env -epy39 -v -- tests/test_domain_py_literal_extra.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 6c38f68dae221e8cfc70c137974b8b88bd3baaab tests/test_domain_py_literal_extra.py
