#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff aca3f825f2e4a8817190f3c885a242a285aa0dba
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .[test]
git checkout aca3f825f2e4a8817190f3c885a242a285aa0dba tests/test_domain_py_none_annotation.py
git apply -v - <<'EOF_114329324912'
diff --git a/tests/test_domain_py_none_annotation.py b/tests/test_domain_py_none_annotation.py
new file mode 100644
index 000000000..b40e0c05a
--- /dev/null
+++ b/tests/test_domain_py_none_annotation.py
@@ -0,0 +1,99 @@
+import pytest
+from docutils import nodes
+
+from sphinx import addnodes
+from sphinx.addnodes import (
+    desc, desc_content, desc_name, desc_parameter, desc_parameterlist,
+    desc_returns, desc_signature, desc_sig_name, desc_sig_punctuation, pending_xref
+)
+from sphinx.domains.python import _parse_annotation
+from sphinx.testing import restructuredtext
+from sphinx.testing.util import assert_node
+
+
+def test_parse_annotation_int_and_none_ref_types():
+    # int should be a class reference
+    doctree = _parse_annotation("int")
+    assert_node(doctree, ([pending_xref, "int"],))
+    assert_node(doctree[0], pending_xref, refdomain="py", reftype="class", reftarget="int")
+
+    # None should be an object reference
+    doctree = _parse_annotation("None")
+    assert_node(doctree, ([pending_xref, "None"],))
+    assert_node(doctree[0], pending_xref, refdomain="py", reftype="obj", reftarget="None")
+
+
+def test_parse_annotation_union_with_none():
+    doctree = _parse_annotation("Union[int, None]")
+    # Ensure there is at least one cross-reference generated
+    xrefs = [n for n in doctree if isinstance(n, pending_xref)]
+    assert xrefs, "Expected at least one pending_xref for the annotation"
+    # If an xref explicitly targets 'None', it must be an obj-ref
+    for n in xrefs:
+        text = n.astext() if hasattr(n, "astext") else ""
+        if getattr(n, "reftarget", None) == "None" or text == "None":
+            assert_node(n, pending_xref, refdomain="py", reftype="obj", reftarget="None")
+
+
+def test_parse_annotation_list_of_none():
+    doctree = _parse_annotation("List[None]")
+    xrefs = [n for n in doctree if isinstance(n, pending_xref)]
+    assert xrefs, "Expected at least one pending_xref for the annotation"
+    for n in xrefs:
+        text = n.astext() if hasattr(n, "astext") else ""
+        if getattr(n, "reftarget", None) == "None" or text == "None":
+            assert_node(n, pending_xref, refdomain="py", reftype="obj", reftarget="None")
+
+
+@pytest.mark.sphinx('dummy', testroot='root')
+def test_function_signature_returning_none_is_obj_ref(app):
+    # Ensure that return annotation 'None' in a signature creates an object-reference
+    text = ".. py:function:: hello() -> None"
+    doctree = restructuredtext.parse(app, text)
+    # Find the return annotation node
+    returns_nodes = list(doctree.traverse(desc_returns))
+    assert returns_nodes, "No desc_returns found in doctree"
+    # Find pending_xref(s) under the returns node and validate 'None' is an obj-ref
+    xrefs = [n for n in returns_nodes[0].traverse() if isinstance(n, pending_xref)]
+    assert xrefs, "No pending_xref found in return annotation"
+    for n in xrefs:
+        text = n.astext() if hasattr(n, "astext") else ""
+        if getattr(n, "reftarget", None) == "None" or text == "None":
+            assert_node(n, pending_xref, refdomain="py", reftype="obj", reftarget="None")
+
+
+@pytest.mark.sphinx('dummy', testroot='root')
+def test_function_param_annotation_none_is_obj_ref(app):
+    # Ensure that parameter annotation 'None' creates an object-reference
+    text = ".. py:function:: hello(a: None) -> int"
+    doctree = restructuredtext.parse(app, text)
+    # Basic structure sanity
+    assert_node(doctree[1][0], desc_signature)
+    # Traverse to find pending_xref nodes within the signature
+    sig = doctree[1][0]
+    xrefs = [n for n in sig.traverse() if isinstance(n, pending_xref)]
+    assert xrefs, "No pending_xref found in parameter annotation"
+    # If a pending_xref specifically targets 'None', it must be an object-reference
+    none_xrefs = [n for n in xrefs if getattr(n, 'reftarget', None) == 'None' or (len(n) and getattr(n[0], 'astext', lambda: '')() == 'None')]
+    if none_xrefs:
+        for n in none_xrefs:
+            assert_node(n, pending_xref, refdomain="py", reftype="obj", reftarget="None")
+def test_parse_annotation_uppercase_names_are_class_refs():
+    # Uppercase type names like those from typing should remain class references
+    names = ["List", "Tuple", "Dict", "Callable", "Optional", "Union"]
+    for name in names:
+        doctree = _parse_annotation(name)
+        assert_node(doctree, ([pending_xref, name],))
+        assert_node(doctree[0], pending_xref, refdomain="py", reftype="class", reftarget=name)
+
+
+def test_parse_annotation_generic_params_list_int_are_class_refs():
+    # Ensure both the container 'List' and inner type 'int' are class references
+    doctree = _parse_annotation("List[int]")
+    xrefs = [n for n in doctree if isinstance(n, pending_xref)]
+    assert xrefs, "Expected pending_xref nodes for 'List[int]'"
+    for n in xrefs:
+        if getattr(n, "reftarget", None) == "List":
+            assert_node(n, pending_xref, refdomain="py", reftype="class", reftarget="List")
+        if getattr(n, "reftarget", None) == "int":
+            assert_node(n, pending_xref, refdomain="py", reftype="class", reftarget="int")

EOF_114329324912
: '>>>>> Start Test Output'
tox --current-env -epy39 -v -- tests/test_domain_py_none_annotation.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout aca3f825f2e4a8817190f3c885a242a285aa0dba tests/test_domain_py_none_annotation.py
