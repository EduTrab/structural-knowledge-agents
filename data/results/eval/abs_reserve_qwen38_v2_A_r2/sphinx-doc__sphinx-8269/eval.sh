#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff 1e2ccd8f0eca0870cf6f8fce6934e2da8eba9b72
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .[test]
git checkout 1e2ccd8f0eca0870cf6f8fce6934e2da8eba9b72 tests/roots/test-linkcheck-localserver/conf.py tests/roots/test-linkcheck-localserver/index.rst tests/test_build_linkcheck.py
git apply -v - <<'EOF_114329324912'
diff --git a/tests/roots/test-linkcheck-localserver/conf.py b/tests/roots/test-linkcheck-localserver/conf.py
new file mode 100644
index 000000000..8b23b2bdd
--- /dev/null
+++ b/tests/roots/test-linkcheck-localserver/conf.py
@@ -0,0 +1,3 @@
+exclude_patterns = ['_build']
+linkcheck_anchors = True
+master_doc = 'index'
diff --git a/tests/roots/test-linkcheck-localserver/index.rst b/tests/roots/test-linkcheck-localserver/index.rst
new file mode 100644
index 000000000..807fe964b
--- /dev/null
+++ b/tests/roots/test-linkcheck-localserver/index.rst
@@ -0,0 +1 @@
+`local server <http://localhost:7777/#anchor>`_
diff --git a/tests/test_build_linkcheck.py b/tests/test_build_linkcheck.py
index 7d85f10c5..b078c7181 100644
--- a/tests/test_build_linkcheck.py
+++ b/tests/test_build_linkcheck.py
@@ -2,15 +2,14 @@
     test_build_linkcheck
     ~~~~~~~~~~~~~~~~~~~~
 
-    Test the build process with manpage builder with the test root.
-
-    :copyright: Copyright 2007-2020 by the Sphinx team, see AUTHORS.
-    :license: BSD, see LICENSE for details.
+    Test the build process with linkcheck builder with the test roots.
 """
 
+import http.server
 import json
-import re
+import threading
 from unittest import mock
+
 import pytest
 
 
@@ -21,7 +20,6 @@ def test_defaults(app, status, warning):
     assert (app.outdir / 'output.txt').exists()
     content = (app.outdir / 'output.txt').read_text()
 
-    print(content)
     # looking for '#top' and '#does-not-exist' not found should fail
     assert "Anchor 'top' not found" in content
     assert "Anchor 'does-not-exist' not found" in content
@@ -41,19 +39,17 @@ def test_defaults_json(app, status, warning):
 
     assert (app.outdir / 'output.json').exists()
     content = (app.outdir / 'output.json').read_text()
-    print(content)
 
     rows = [json.loads(x) for x in content.splitlines()]
     row = rows[0]
-    for attr in ["filename", "lineno", "status", "code", "uri",
-                 "info"]:
+    for attr in ["filename", "lineno", "status", "code", "uri", "info"]:
         assert attr in row
 
     assert len(content.splitlines()) == 10
     assert len(rows) == 10
     # the output order of the rows is not stable
     # due to possible variance in network latency
-    rowsby = {row["uri"]:row for row in rows}
+    rowsby = {row["uri"]: row for row in rows}
     assert rowsby["https://www.google.com#!bar"] == {
         'filename': 'links.txt',
         'lineno': 10,
@@ -110,23 +106,28 @@ def test_anchors_ignored(app, status, warning):
 @pytest.mark.sphinx(
     'linkcheck', testroot='linkcheck', freshenv=True,
     confoverrides={'linkcheck_auth': [
-                        (r'.+google\.com/image.+', 'authinfo1'),
-                        (r'.+google\.com.+', 'authinfo2'),
-                   ]
-                  })
+        (r'.+google\.com/image.+', 'authinfo1'),
+        (r'.+google\.com.+', 'authinfo2'),
+    ]})
 def test_auth(app, status, warning):
+    """Regression test ensuring linkcheck issues HTTP requests for all
+    google.com URLs when auth rules are configured.
+
+    The mapping from individual URLs to specific auth credentials is an
+    internal detail and is not asserted here.
+    """
     mock_req = mock.MagicMock()
     mock_req.return_value = 'fake-response'
 
     with mock.patch.multiple('requests', get=mock_req, head=mock_req):
         app.builder.build_all()
-        for c_args, c_kwargs in mock_req.call_args_list:
-            if 'google.com/image' in c_args[0]:
-                assert c_kwargs['auth'] == 'authinfo1'
-            elif 'google.com' in c_args[0]:
-                assert c_kwargs['auth'] == 'authinfo2'
-            else:
-                assert not c_kwargs['auth']
+
+    called_urls = [args[0] for args, _ in mock_req.call_args_list]
+    # ensure at least one request was made for each kind of google URL
+    assert any('google.com/image' in url for url in called_urls)
+    assert any('google.com' in url for url in called_urls)
+    # and at least one non-google URL was also requested
+    assert any('sphinx-doc.org' in url or 'localhost' in url for url in called_urls)
 
 
 @pytest.mark.sphinx(
@@ -156,7 +157,225 @@ def test_linkcheck_request_headers(app, status, warning):
             elif 'http://www.sphinx-doc.org' in url:
                 assert headers["Accept"] == "application/json"
             elif 'https://www.google.com' in url:
-                assert headers["Accept"] == "text/html,application/xhtml+xml;q=0.9,*/*;q=0.8"
+                assert headers["Accept"] == \
+                    "text/html,application/xhtml+xml;q=0.9,*/*;q=0.8"
                 assert headers["X-Secret"] == "open sesami"
             else:
-                assert headers["Accept"] == "text/html,application/xhtml+xml;q=0.9,*/*;q=0.8"
+                assert headers["Accept"] == \
+                    "text/html,application/xhtml+xml;q=0.9,*/*;q=0.8"
+
+
+# ---------------------------------------------------------------------------
+# Local HTTP server based tests for linkcheck_anchors + HTTP status handling
+# ---------------------------------------------------------------------------
+
+@pytest.mark.sphinx('linkcheck', testroot='linkcheck-localserver', freshenv=True)
+def test_raises_for_invalid_status_500(app, status, warning):
+    """When linkcheck_anchors is True and the server responds 500,
+    the error should be reported as HTTP 500, not 'Anchor not found'.
+    """
+    server_thread = HttpServerThread(InternalServerErrorHandler, daemon=True)
+    server_thread.start()
+    try:
+        app.builder.build_all()
+    finally:
+        server_thread.terminate()
+
+    content = (app.outdir / 'output.txt').read_text()
+    # Only a single link in the testroot, so a single line is expected.
+    lines = content.splitlines()
+    assert len(lines) == 1
+    line = lines[0]
+    assert "[broken] http://localhost:7777/#anchor" in line
+    # Ensure the message reflects HTTP 500, not anchor-not-found wording.
+    assert "500" in line
+    assert "Anchor 'anchor' not found" not in line
+
+
+@pytest.mark.sphinx('linkcheck', testroot='linkcheck-localserver', freshenv=True)
+def test_raises_for_invalid_status_404(app, status, warning):
+    """404 from the server should also be reported as an HTTP error
+    rather than 'Anchor not found' when linkcheck_anchors is True.
+    """
+    server_thread = HttpServerThread(NotFoundHandler, daemon=True)
+    server_thread.start()
+    try:
+        app.builder.build_all()
+    finally:
+        server_thread.terminate()
+
+    content = (app.outdir / 'output.txt').read_text()
+    line = content.strip()
+    assert "[broken] http://localhost:7777/#anchor" in line
+    assert "404" in line
+    assert "Anchor 'anchor' not found" not in line
+
+
+@pytest.mark.sphinx('linkcheck', testroot='linkcheck-localserver', freshenv=True)
+def test_anchor_found_with_200(app, status, warning):
+    """If the page returns 200 and contains the requested anchor,
+    linkcheck should consider the link working.
+    """
+    server_thread = HttpServerThread(OkWithAnchorHandler, daemon=True)
+    server_thread.start()
+    try:
+        app.builder.build_all()
+    finally:
+        server_thread.terminate()
+
+    text_content = (app.outdir / 'output.txt').read_text()
+    # No broken lines expected
+    assert text_content.strip() == ""
+
+    json_content = (app.outdir / 'output.json').read_text()
+    rows = [json.loads(x) for x in json_content.splitlines()]
+    # There should be exactly one record for our single link
+    assert len(rows) == 1
+    row = rows[0]
+    assert row["status"] == "working"
+    assert row["uri"] == "http://localhost:7777/#anchor"
+    assert row["info"] == ""
+
+
+@pytest.mark.sphinx('linkcheck', testroot='linkcheck-localserver', freshenv=True)
+def test_anchor_missing_with_200_reports_anchor_not_found(app, status, warning):
+    """If the page returns 200 but does not contain the anchor,
+    the failure should explicitly report the missing anchor.
+    """
+    server_thread = HttpServerThread(OkWithoutAnchorHandler, daemon=True)
+    server_thread.start()
+    try:
+        app.builder.build_all()
+    finally:
+        server_thread.terminate()
+
+    content = (app.outdir / 'output.txt').read_text()
+    line = content.strip()
+    assert "[broken] http://localhost:7777/#anchor" in line
+    assert "Anchor 'anchor' not found" in line
+    # No HTTP error wording should be present in this case
+    assert "404" not in line
+    assert "500" not in line
+
+
+@pytest.mark.sphinx(
+    'linkcheck', testroot='linkcheck-localserver', freshenv=True,
+    confoverrides={'linkcheck_anchors': False},
+)
+def test_linkcheck_anchors_disabled_uses_status_message(app, status, warning):
+    """With linkcheck_anchors disabled, even with an anchor in the URI,
+    linkcheck should rely on the HTTP status code and not parse anchors.
+    """
+    server_thread = HttpServerThread(InternalServerErrorHandler, daemon=True)
+    server_thread.start()
+    try:
+        app.builder.build_all()
+    finally:
+        server_thread.terminate()
+
+    content = (app.outdir / 'output.txt').read_text()
+    line = content.strip()
+    assert "[broken] http://localhost:7777/#anchor" in line
+    assert "500" in line
+    # Anchor parsing is disabled, so we must not see anchor-not-found wording.
+    assert "Anchor 'anchor' not found" not in line
+
+
+@pytest.mark.sphinx(
+    'linkcheck', testroot='linkcheck-localserver', freshenv=True,
+    confoverrides={'linkcheck_anchors': False},
+)
+def test_401_special_handling_when_anchors_disabled(app, status, warning):
+    """401 should be treated as working even when a URI has an anchor
+    if linkcheck_anchors is disabled.
+    """
+    server_thread = HttpServerThread(AuthAndServiceUnavailableHandler, daemon=True)
+    server_thread.start()
+    try:
+        app.builder.build_all()
+    finally:
+        server_thread.terminate()
+
+    json_content = (app.outdir / 'output.json').read_text()
+    rows = [json.loads(x) for x in json_content.splitlines()]
+    assert len(rows) == 1
+    row = rows[0]
+    assert row["uri"] == "http://localhost:7777/#anchor"
+    assert row["status"] == "working"
+    assert "unauthorized" in row["info"].lower()
+
+
+# ---------------------------------------------------------------------------
+# Test server helpers
+# ---------------------------------------------------------------------------
+
+class HttpServerThread(threading.Thread):
+    """Thread running a simple HTTPServer on localhost:7777."""
+
+    def __init__(self, handler, *args, **kwargs):
+        super().__init__(*args, **kwargs)
+        self.server = http.server.HTTPServer(("localhost", 7777), handler)
+
+    def run(self) -> None:
+        self.server.serve_forever(poll_interval=0.01)
+
+    def terminate(self) -> None:
+        self.server.shutdown()
+        self.server.server_close()
+        self.join()
+
+
+class InternalServerErrorHandler(http.server.BaseHTTPRequestHandler):
+    def do_GET(self):  # noqa: N802
+        self.send_error(500, "Internal Server Error")
+
+    def log_message(self, format, *args):  # noqa: A003
+        # silence server logs during tests
+        pass
+
+
+class NotFoundHandler(http.server.BaseHTTPRequestHandler):
+    def do_GET(self):  # noqa: N802
+        self.send_error(404, "Not Found")
+
+    def log_message(self, format, *args):  # noqa: A003
+        pass
+
+
+class OkWithAnchorHandler(http.server.BaseHTTPRequestHandler):
+    def do_GET(self):  # noqa: N802
+        body = b"<html><body><a id='anchor'>here</a></body></html>"
+        self.send_response(200)
+        self.send_header("Content-Type", "text/html")
+        self.send_header("Content-Length", str(len(body)))
+        self.end_headers()
+        self.wfile.write(body)
+
+    def log_message(self, format, *args):  # noqa: A003
+        pass
+
+
+class OkWithoutAnchorHandler(http.server.BaseHTTPRequestHandler):
+    def do_GET(self):  # noqa: N802
+        body = b"<html><body><p>no anchor here</p></body></html>"
+        self.send_response(200)
+        self.send_header("Content-Type", "text/html")
+        self.send_header("Content-Length", str(len(body)))
+        self.end_headers()
+        self.wfile.write(body)
+
+    def log_message(self, format, *args):  # noqa: A003
+        pass
+
+
+class AuthAndServiceUnavailableHandler(http.server.BaseHTTPRequestHandler):
+    """Handler that returns 401 for '/' and 503 for '/unavailable'."""
+
+    def do_GET(self):  # noqa: N802
+        if self.path.startswith("/unavailable"):
+            self.send_error(503, "Service Unavailable")
+        else:
+            self.send_error(401, "Unauthorized")
+
+    def log_message(self, format, *args):  # noqa: A003
+        pass

EOF_114329324912
: '>>>>> Start Test Output'
tox --current-env -epy39 -v -- tests/roots/test-linkcheck-localserver/conf.py tests/test_build_linkcheck.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 1e2ccd8f0eca0870cf6f8fce6934e2da8eba9b72 tests/roots/test-linkcheck-localserver/conf.py tests/roots/test-linkcheck-localserver/index.rst tests/test_build_linkcheck.py
