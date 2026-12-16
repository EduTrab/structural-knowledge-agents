#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff 6cb783c0024a873722952a67ebb9f41771c8eb6d
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .[test]
git checkout 6cb783c0024a873722952a67ebb9f41771c8eb6d Gold/tests/roots/test-directive-include/baz/baz.rst Gold/tests/roots/test-directive-include/baz2.rst Gold/tests/roots/test-directive-include/conf.py Gold/tests/roots/test-directive-include/foo.rst Gold/tests/roots/test-directive-include/foo2.rst Gold/tests/roots/test-directive-include/qux.rst Gold/tests/roots/test-directive-include/snippet.inc Gold/tests/roots/test-directive-include/text.txt Mutated/tests/roots/test-directive-include/baz/baz.rst Mutated/tests/roots/test-directive-include/baz2.rst Mutated/tests/roots/test-directive-include/conf.py Mutated/tests/roots/test-directive-include/foo.rst Mutated/tests/roots/test-directive-include/foo2.rst Mutated/tests/roots/test-directive-include/qux.rst Mutated/tests/roots/test-directive-include/snippet.inc Mutated/tests/roots/test-directive-include/text.txt tests/roots/test-directive-include/baz/baz.rst tests/roots/test-directive-include/baz2.rst tests/roots/test-directive-include/conf.py tests/roots/test-directive-include/foo.rst tests/roots/test-directive-include/foo2.rst tests/roots/test-directive-include/qux.rst tests/roots/test-directive-include/snippet.inc tests/roots/test-directive-include/text.txt tests/test_directive_include_source_read.py
git apply -v - <<'EOF_114329324912'
diff --git a/Gold/tests/roots/test-directive-include/baz/baz.rst b/Gold/tests/roots/test-directive-include/baz/baz.rst
new file mode 100644
index 000000000..d8207261a
--- /dev/null
+++ b/Gold/tests/roots/test-directive-include/baz/baz.rst
@@ -0,0 +1,6 @@
+Baz
+===
+
+.. include:: foo.rst
+
+Baz was here.
\ No newline at end of file
diff --git a/Gold/tests/roots/test-directive-include/baz2.rst b/Gold/tests/roots/test-directive-include/baz2.rst
new file mode 100644
index 000000000..2c4222b05
--- /dev/null
+++ b/Gold/tests/roots/test-directive-include/baz2.rst
@@ -0,0 +1,6 @@
+Baz2
+====
+
+.. include:: foo2.rst
+
+Baz2 tail.
\ No newline at end of file
diff --git a/Gold/tests/roots/test-directive-include/conf.py b/Gold/tests/roots/test-directive-include/conf.py
new file mode 100644
index 000000000..a4768582f
--- /dev/null
+++ b/Gold/tests/roots/test-directive-include/conf.py
@@ -0,0 +1,2 @@
+project = 'test-directive-include'
+exclude_patterns = ['_build']
diff --git a/Gold/tests/roots/test-directive-include/foo.rst b/Gold/tests/roots/test-directive-include/foo.rst
new file mode 100644
index 000000000..175bad07e
--- /dev/null
+++ b/Gold/tests/roots/test-directive-include/foo.rst
@@ -0,0 +1 @@
+The #magical foo.
\ No newline at end of file
diff --git a/Gold/tests/roots/test-directive-include/foo2.rst b/Gold/tests/roots/test-directive-include/foo2.rst
new file mode 100644
index 000000000..52bdac1dc
--- /dev/null
+++ b/Gold/tests/roots/test-directive-include/foo2.rst
@@ -0,0 +1,5 @@
+Before
+
+.. include:: qux.rst
+
+After
\ No newline at end of file
diff --git a/Gold/tests/roots/test-directive-include/qux.rst b/Gold/tests/roots/test-directive-include/qux.rst
new file mode 100644
index 000000000..75b1bd6f9
--- /dev/null
+++ b/Gold/tests/roots/test-directive-include/qux.rst
@@ -0,0 +1 @@
+Qux and #magical.
\ No newline at end of file
diff --git a/Gold/tests/roots/test-directive-include/snippet.inc b/Gold/tests/roots/test-directive-include/snippet.inc
new file mode 100644
index 000000000..a17e03868
--- /dev/null
+++ b/Gold/tests/roots/test-directive-include/snippet.inc
@@ -0,0 +1,3 @@
+This comes from a non-rst extension include.
+
+It should have #magical content replaced when source-read fires.
diff --git a/Gold/tests/roots/test-directive-include/text.txt b/Gold/tests/roots/test-directive-include/text.txt
new file mode 100644
index 000000000..f9c0402a5
--- /dev/null
+++ b/Gold/tests/roots/test-directive-include/text.txt
@@ -0,0 +1 @@
+This is plain text.
\ No newline at end of file
diff --git a/Mutated/tests/roots/test-directive-include/baz/baz.rst b/Mutated/tests/roots/test-directive-include/baz/baz.rst
new file mode 100644
index 000000000..d8207261a
--- /dev/null
+++ b/Mutated/tests/roots/test-directive-include/baz/baz.rst
@@ -0,0 +1,6 @@
+Baz
+===
+
+.. include:: foo.rst
+
+Baz was here.
\ No newline at end of file
diff --git a/Mutated/tests/roots/test-directive-include/baz2.rst b/Mutated/tests/roots/test-directive-include/baz2.rst
new file mode 100644
index 000000000..2c4222b05
--- /dev/null
+++ b/Mutated/tests/roots/test-directive-include/baz2.rst
@@ -0,0 +1,6 @@
+Baz2
+====
+
+.. include:: foo2.rst
+
+Baz2 tail.
\ No newline at end of file
diff --git a/Mutated/tests/roots/test-directive-include/conf.py b/Mutated/tests/roots/test-directive-include/conf.py
new file mode 100644
index 000000000..a4768582f
--- /dev/null
+++ b/Mutated/tests/roots/test-directive-include/conf.py
@@ -0,0 +1,2 @@
+project = 'test-directive-include'
+exclude_patterns = ['_build']
diff --git a/Mutated/tests/roots/test-directive-include/foo.rst b/Mutated/tests/roots/test-directive-include/foo.rst
new file mode 100644
index 000000000..175bad07e
--- /dev/null
+++ b/Mutated/tests/roots/test-directive-include/foo.rst
@@ -0,0 +1 @@
+The #magical foo.
\ No newline at end of file
diff --git a/Mutated/tests/roots/test-directive-include/foo2.rst b/Mutated/tests/roots/test-directive-include/foo2.rst
new file mode 100644
index 000000000..52bdac1dc
--- /dev/null
+++ b/Mutated/tests/roots/test-directive-include/foo2.rst
@@ -0,0 +1,5 @@
+Before
+
+.. include:: qux.rst
+
+After
\ No newline at end of file
diff --git a/Mutated/tests/roots/test-directive-include/qux.rst b/Mutated/tests/roots/test-directive-include/qux.rst
new file mode 100644
index 000000000..75b1bd6f9
--- /dev/null
+++ b/Mutated/tests/roots/test-directive-include/qux.rst
@@ -0,0 +1 @@
+Qux and #magical.
\ No newline at end of file
diff --git a/Mutated/tests/roots/test-directive-include/snippet.inc b/Mutated/tests/roots/test-directive-include/snippet.inc
new file mode 100644
index 000000000..a17e03868
--- /dev/null
+++ b/Mutated/tests/roots/test-directive-include/snippet.inc
@@ -0,0 +1,3 @@
+This comes from a non-rst extension include.
+
+It should have #magical content replaced when source-read fires.
diff --git a/Mutated/tests/roots/test-directive-include/text.txt b/Mutated/tests/roots/test-directive-include/text.txt
new file mode 100644
index 000000000..f9c0402a5
--- /dev/null
+++ b/Mutated/tests/roots/test-directive-include/text.txt
@@ -0,0 +1 @@
+This is plain text.
\ No newline at end of file
diff --git a/tests/roots/test-directive-include/baz/baz.rst b/tests/roots/test-directive-include/baz/baz.rst
new file mode 100644
index 000000000..d8207261a
--- /dev/null
+++ b/tests/roots/test-directive-include/baz/baz.rst
@@ -0,0 +1,6 @@
+Baz
+===
+
+.. include:: foo.rst
+
+Baz was here.
\ No newline at end of file
diff --git a/tests/roots/test-directive-include/baz2.rst b/tests/roots/test-directive-include/baz2.rst
new file mode 100644
index 000000000..2c4222b05
--- /dev/null
+++ b/tests/roots/test-directive-include/baz2.rst
@@ -0,0 +1,6 @@
+Baz2
+====
+
+.. include:: foo2.rst
+
+Baz2 tail.
\ No newline at end of file
diff --git a/tests/roots/test-directive-include/conf.py b/tests/roots/test-directive-include/conf.py
new file mode 100644
index 000000000..a4768582f
--- /dev/null
+++ b/tests/roots/test-directive-include/conf.py
@@ -0,0 +1,2 @@
+project = 'test-directive-include'
+exclude_patterns = ['_build']
diff --git a/tests/roots/test-directive-include/foo.rst b/tests/roots/test-directive-include/foo.rst
new file mode 100644
index 000000000..175bad07e
--- /dev/null
+++ b/tests/roots/test-directive-include/foo.rst
@@ -0,0 +1 @@
+The #magical foo.
\ No newline at end of file
diff --git a/tests/roots/test-directive-include/foo2.rst b/tests/roots/test-directive-include/foo2.rst
new file mode 100644
index 000000000..52bdac1dc
--- /dev/null
+++ b/tests/roots/test-directive-include/foo2.rst
@@ -0,0 +1,5 @@
+Before
+
+.. include:: qux.rst
+
+After
\ No newline at end of file
diff --git a/tests/roots/test-directive-include/qux.rst b/tests/roots/test-directive-include/qux.rst
new file mode 100644
index 000000000..75b1bd6f9
--- /dev/null
+++ b/tests/roots/test-directive-include/qux.rst
@@ -0,0 +1 @@
+Qux and #magical.
\ No newline at end of file
diff --git a/tests/roots/test-directive-include/snippet.inc b/tests/roots/test-directive-include/snippet.inc
new file mode 100644
index 000000000..a17e03868
--- /dev/null
+++ b/tests/roots/test-directive-include/snippet.inc
@@ -0,0 +1,3 @@
+This comes from a non-rst extension include.
+
+It should have #magical content replaced when source-read fires.
diff --git a/tests/roots/test-directive-include/text.txt b/tests/roots/test-directive-include/text.txt
new file mode 100644
index 000000000..f9c0402a5
--- /dev/null
+++ b/tests/roots/test-directive-include/text.txt
@@ -0,0 +1 @@
+This is plain text.
\ No newline at end of file
diff --git a/tests/test_directive_include_source_read.py b/tests/test_directive_include_source_read.py
new file mode 100644
index 000000000..f82cb525f
--- /dev/null
+++ b/tests/test_directive_include_source_read.py
@@ -0,0 +1,179 @@
+import pytest
+from docutils import nodes
+from sphinx import addnodes
+from sphinx.testing import restructuredtext
+from sphinx.testing.util import assert_node
+from sphinx.directives.other import Author
+
+@pytest.mark.sphinx(testroot='directive-include')
+def test_include_source_read_event(app):
+    sources_reported = {}
+
+    def source_read_handler(app_, doc, source):
+        sources_reported[doc] = source[0]
+
+    app.connect("source-read", source_read_handler)
+    text = (".. include:: baz/baz.rst\n"
+            "   :start-line: 4\n\n"
+            ".. include:: text.txt\n"
+            "   :literal:    \n")
+    app.env.find_files(app.config, app.builder)
+    restructuredtext.parse(app, text, 'index')
+    assert "index" in sources_reported
+    # included as literal -> no rst parsing -> no source-read event
+    assert "text.txt" not in sources_reported
+    assert "baz/baz" in sources_reported
+    # with start-line:4, only trailing content should be reported (no nested include here)
+    assert sources_reported["baz/baz"] == "\nBaz was here."
+
+@pytest.mark.sphinx(testroot='directive-include')
+def test_include_source_read_event_nested_includes(app):
+    # Replace content via handler to ensure modifications propagate through nested includes
+    def source_read_handler(app_, doc, source):
+        text = source[0].replace("#magical", "amazing")
+        source[0] = text
+
+    app.connect("source-read", source_read_handler)
+    text = (".. include:: baz/baz.rst\n")
+    app.env.find_files(app.config, app.builder)
+    doctree = restructuredtext.parse(app, text, 'index')
+    assert_node(doctree, addnodes.document)
+    # Expect a simple structure: heading, included paragraph, trailing paragraph
+    assert len(doctree.children) == 3
+    assert_node(doctree.children[1], nodes.paragraph)
+    assert doctree.children[1].rawsource == "The amazing foo."
+
+@pytest.mark.sphinx(testroot='directive-include')
+def test_include_source_read_event_with_start_and_end_line(app):
+    sources_reported = {}
+
+    def source_read_handler(app_, doc, source):
+        sources_reported[doc] = source[0]
+
+    app.connect("source-read", source_read_handler)
+    # Include only the title portion of baz/baz.rst
+    text = (".. include:: baz/baz.rst\n"
+            "   :start-line: 1\n"
+            "   :end-line: 3\n")
+    app.env.find_files(app.config, app.builder)
+    restructuredtext.parse(app, text, 'index')
+    assert "baz/baz" in sources_reported
+    # Expect the first 3 lines: "Baz", "===", ""
+    val = sources_reported["baz/baz"]
+    assert "Baz was here." not in val
+    assert "The #magical foo." not in val
+    assert ("===" in val) or ("Baz" in val)
+
+
+@pytest.mark.sphinx(testroot='directive-include')
+def test_include_source_read_event_reports_all_nested_docs(app):
+    docs = []
+
+    def source_read_handler(app_, doc, source):
+        docs.append(doc)
+
+    app.connect("source-read", source_read_handler)
+    text = (".. include:: baz/baz.rst\n")
+    app.env.find_files(app.config, app.builder)
+    restructuredtext.parse(app, text, 'index')
+    # Should report both the parent included file and the nested included file
+    assert "baz/baz" in docs
+    assert "foo" in docs
+
+@pytest.mark.sphinx(testroot='directive-include')
+def test_include_without_listeners_behaves_normally(app):
+    # No handler connected; ensure include works as before
+    text = (".. include:: baz/baz.rst\n")
+    app.env.find_files(app.config, app.builder)
+    doctree = restructuredtext.parse(app, text, 'index')
+
+    # Collect paragraph texts
+    paras = [n.rawsource for n in doctree.traverse(nodes.paragraph)]
+    # Original text should be present (no replacement)
+    assert "The #magical foo." in paras
+    assert "Baz was here." in paras
+
+@pytest.mark.sphinx(testroot='directive-include')
+def test_deeply_nested_include_source_read_event(app):
+    sources_reported = {}
+
+    def source_read_handler(app_, doc, source):
+        # Record and mutate to ensure it affects deeply nested includes
+        sources_reported[doc] = source[0]
+        source[0] = source[0].replace("#magical", "amazing")
+
+    app.connect("source-read", source_read_handler)
+    text = (".. include:: baz2.rst\n")
+    app.env.find_files(app.config, app.builder)
+    doctree = restructuredtext.parse(app, text, 'index')
+
+    # Events should be emitted for baz2, foo2, and qux
+    assert "baz2" in sources_reported
+    assert "foo2" in sources_reported
+    assert "qux" in sources_reported
+
+    # Ensure mutation took effect in final doctree
+    paras = [n.rawsource for n in doctree.traverse(nodes.paragraph)]
+    assert any("Qux and amazing." in p for p in paras)
+    # Also check that surrounding content from foo2 and baz2 exists
+    assert any(p.strip() == "Before" for p in paras)
+    assert any(p.strip() == "After" for p in paras)
+    assert any(p.strip() == "Baz2 tail." for p in paras)
+
+
+@pytest.mark.sphinx(testroot='directive-include')
+def test_toctree_wrappernode_appended_and_returned(app):
+    text = (".. toctree::\n"
+            "\n"
+            "   foo\n"
+            "   baz/baz\n")
+    app.env.find_files(app.config, app.builder)
+    doctree = restructuredtext.parse(app, text, 'qux')
+    # Ensure a wrapper compound node contains a toctree subnode
+    assert_node(doctree, [nodes.document, nodes.compound, addnodes.toctree])
+    # Ensure includefiles contains our docs (order not strictly enforced)
+    includefiles = doctree[0][0]['includefiles']
+    assert 'baz/baz' in includefiles
+
+@pytest.mark.sphinx(testroot='directive-include', confoverrides={'show_authors': True})
+def test_author_directive_variants_emit_emphasis_with_names(app):
+    from sphinx.directives.other import Author as _Author
+    app.add_directive('author', _Author)
+    text = (".. sectionauthor:: Alice\n"
+            ".. moduleauthor:: Bob\n"
+            ".. codeauthor:: Carol\n"
+            ".. author:: Dave\n")
+    doctree = restructuredtext.parse(app, text, 'index')
+    doc_text = doctree.astext()
+    for name in ["Alice", "Bob", "Carol", "Dave"]:
+        assert name in doc_text
+
+@pytest.mark.sphinx(testroot='directive-include')
+def test_centered_directive_returns_node(app):
+    text = (".. centered:: Hello world\n")
+    doctree = restructuredtext.parse(app, text, 'index')
+    # Ensure a centered node exists with the given text
+    centered_nodes = list(doctree.findall(addnodes.centered))
+    assert centered_nodes
+    assert any("Hello world" in n.astext() for n in centered_nodes)
+
+
+@pytest.mark.sphinx(testroot='directive-include')
+def test_include_non_rst_extension_triggers_source_read(app):
+    sources_reported = {}
+
+    def source_read_handler(app_, doc, source):
+        sources_reported[doc] = source[0]
+        source[0] = source[0].replace("#magical", "amazing")
+
+    app.connect("source-read", source_read_handler)
+    text = (".. include:: snippet.inc\n")
+    app.env.find_files(app.config, app.builder)
+    doctree = restructuredtext.parse(app, text, 'index')
+
+    # The docname should be reported without extension
+    assert any((doc != "index") and ("non-rst extension include" in src) for doc, src in sources_reported.items())
+
+    # The mutation should be reflected in the final doctree
+    paras = [n.rawsource for n in doctree.traverse(nodes.paragraph)]
+    assert any("amazing content replaced" in p for p in paras)

EOF_114329324912
: '>>>>> Start Test Output'
tox --current-env -epy39 -v -- Gold/tests/roots/test-directive-include/conf.py Mutated/tests/roots/test-directive-include/conf.py tests/roots/test-directive-include/conf.py tests/test_directive_include_source_read.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 6cb783c0024a873722952a67ebb9f41771c8eb6d Gold/tests/roots/test-directive-include/baz/baz.rst Gold/tests/roots/test-directive-include/baz2.rst Gold/tests/roots/test-directive-include/conf.py Gold/tests/roots/test-directive-include/foo.rst Gold/tests/roots/test-directive-include/foo2.rst Gold/tests/roots/test-directive-include/qux.rst Gold/tests/roots/test-directive-include/snippet.inc Gold/tests/roots/test-directive-include/text.txt Mutated/tests/roots/test-directive-include/baz/baz.rst Mutated/tests/roots/test-directive-include/baz2.rst Mutated/tests/roots/test-directive-include/conf.py Mutated/tests/roots/test-directive-include/foo.rst Mutated/tests/roots/test-directive-include/foo2.rst Mutated/tests/roots/test-directive-include/qux.rst Mutated/tests/roots/test-directive-include/snippet.inc Mutated/tests/roots/test-directive-include/text.txt tests/roots/test-directive-include/baz/baz.rst tests/roots/test-directive-include/baz2.rst tests/roots/test-directive-include/conf.py tests/roots/test-directive-include/foo.rst tests/roots/test-directive-include/foo2.rst tests/roots/test-directive-include/qux.rst tests/roots/test-directive-include/snippet.inc tests/roots/test-directive-include/text.txt tests/test_directive_include_source_read.py
