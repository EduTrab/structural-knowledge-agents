#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff f30284ef926ebaf04b176f21b421e2dffc679792
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .[test]
git checkout f30284ef926ebaf04b176f21b421e2dffc679792 tests/roots/test-linkcheck-local/conf.py tests/roots/test-linkcheck-local/links.txt tests/roots/test-linkcheck-local/path/to/exists tests/test_build_linkcheck_local.py
git apply -v - <<'EOF_114329324912'
diff --git a/tests/roots/test-linkcheck-local/conf.py b/tests/roots/test-linkcheck-local/conf.py
new file mode 100644
index 000000000..ae8ef24b7
--- /dev/null
+++ b/tests/roots/test-linkcheck-local/conf.py
@@ -0,0 +1,4 @@
+master_doc = 'links'
+source_suffix = '.txt'
+exclude_patterns = ['_build']
+linkcheck_anchors = True
diff --git a/tests/roots/test-linkcheck-local/links.txt b/tests/roots/test-linkcheck-local/links.txt
new file mode 100644
index 000000000..33381d4cd
--- /dev/null
+++ b/tests/roots/test-linkcheck-local/links.txt
@@ -0,0 +1,9 @@
+Local and unsupported scheme link tests
+
+* `Valid local file <conf.py>`_
+* `Valid local file in subdir <path/to/exists>`_
+* `Invalid local file <path/to/notfound>`_
+* `Invalid colon local file <path:to/notfound>`_
+* `Unsupported ftp scheme <ftp://example.com/resource>`_
+* `Unsupported mailto scheme <mailto:someone@example.com>`_
+* `Unsupported file scheme <file://localhost/etc/passwd>`_
diff --git a/tests/roots/test-linkcheck-local/path/to/exists b/tests/roots/test-linkcheck-local/path/to/exists
new file mode 100644
index 000000000..044c92dc6
--- /dev/null
+++ b/tests/roots/test-linkcheck-local/path/to/exists
@@ -0,0 +1 @@
+I exist
diff --git a/tests/test_build_linkcheck_local.py b/tests/test_build_linkcheck_local.py
new file mode 100644
index 000000000..9724f3601
--- /dev/null
+++ b/tests/test_build_linkcheck_local.py
@@ -0,0 +1,58 @@
+import json
+import pytest
+
+@pytest.mark.sphinx('linkcheck', testroot='linkcheck-local', freshenv=True)
+def test_local_links_statuses(app, status, warning):
+    app.builder.build_all()
+
+    # Verify output files exist
+    assert (app.outdir / 'output.txt').exists()
+    assert (app.outdir / 'output.json').exists()
+
+    txt = (app.outdir / 'output.txt').read_text()
+    content = (app.outdir / 'output.json').read_text()
+    rows = [json.loads(x) for x in content.splitlines() if x.strip()]
+    rowsby = {row["uri"]: row for row in rows}
+
+    # Existing local files should be marked working (in JSON) and not appear in output.txt
+    assert rowsby['conf.py']['status'] == 'working'
+    assert rowsby['path/to/exists']['status'] == 'working'
+    assert 'conf.py' not in txt
+    assert 'path/to/exists' not in txt
+
+    # Missing local file should be marked broken, and appear in output.txt
+    assert rowsby['path/to/notfound']['status'] == 'broken'
+    assert 'path/to/notfound' in txt
+    # Colon-containing local-like path without // should be treated as local and broken
+
+
+    # Non-supported URI schemes should be unchecked
+    assert rowsby['ftp://example.com/resource']['status'] == 'unchecked'
+    assert rowsby['mailto:someone@example.com']['status'] == 'unchecked'
+
+    # Basic structure checks
+    for key in ("filename", "lineno", "status", "code", "uri", "info"):
+        assert key in rows[0]
+
+@pytest.mark.sphinx(
+    'linkcheck', testroot='linkcheck-local', freshenv=True,
+    confoverrides={'linkcheck_ignore': [r'path/to/notfound']}
+)
+def test_local_links_can_be_ignored(app, status, warning):
+    app.builder.build_all()
+
+    # Verify output files exist
+    assert (app.outdir / 'output.txt').exists()
+    assert (app.outdir / 'output.json').exists()
+
+    txt = (app.outdir / 'output.txt').read_text()
+    content = (app.outdir / 'output.json').read_text()
+    rows = [json.loads(x) for x in content.splitlines() if x.strip()]
+    rowsby = {row["uri"]: row for row in rows}
+
+    # The ignored local path should be reported as ignored and not appear in output.txt
+    assert rowsby['path/to/notfound']['status'] == 'ignored'
+    assert "path/to/notfound" not in txt
+
+    # Still verify that valid local file is working
+    assert rowsby['conf.py']['status'] == 'working'

EOF_114329324912
: '>>>>> Start Test Output'
tox --current-env -epy39 -v -- tests/roots/test-linkcheck-local/conf.py tests/test_build_linkcheck_local.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout f30284ef926ebaf04b176f21b421e2dffc679792 tests/roots/test-linkcheck-local/conf.py tests/roots/test-linkcheck-local/links.txt tests/roots/test-linkcheck-local/path/to/exists tests/test_build_linkcheck_local.py
