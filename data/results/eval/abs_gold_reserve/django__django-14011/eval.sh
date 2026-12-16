#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff e4430f22c8e3d29ce5d9d0263fba57121938d06d
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .
git checkout e4430f22c8e3d29ce5d9d0263fba57121938d06d tests/servers/test_close_connections.py tests/servers/tests.py
git apply -v - <<'EOF_114329324912'
diff --git a/tests/servers/test_close_connections.py b/tests/servers/test_close_connections.py
new file mode 100644
index 0000000000..f787434907
--- /dev/null
+++ b/tests/servers/test_close_connections.py
@@ -0,0 +1,216 @@
+import threading
+from urllib.request import urlopen
+
+from django.db import DEFAULT_DB_ALIAS, connections
+from django.core.servers.basehttp import ThreadedWSGIServer
+from django.test.testcases import LiveServerThread, QuietWSGIRequestHandler
+
+from .tests import LiveServerBase
+
+# Define a non-sqlite alias and a minimal fake connection object to simulate a
+# non-sql backend connection. This object includes a close() method to be safe
+# when connections.close_all() is invoked.
+NON_SQL_ALIAS = 'non_sql_alias'
+
+
+class FakeNonSqlConnection:
+    vendor = 'postgresql'
+
+    def close(self):
+        # No-op close to satisfy connections.close_all().
+        self.close_called = True
+
+
+NON_SQL_FAKE_CONN = FakeNonSqlConnection()
+
+DEFAULT_PROXY_OVERRIDE = None
+
+
+class ProxyConnection:
+    def __init__(self, wrapped, alias=None):
+        self._wrapped = wrapped
+        self.alias = alias or getattr(wrapped, 'alias', DEFAULT_DB_ALIAS)
+        self.close_called = False
+
+    def close(self):
+        self.close_called = True
+        try:
+            return self._wrapped.close()
+        except Exception:
+            # Underlying close may be a no-op (e.g., in-memory SQLite).
+            return None
+
+    def __getattr__(self, name):
+        return getattr(self._wrapped, name)
+
+
+
+class InstrumentedThreadedServer(ThreadedWSGIServer):
+    """
+    A ThreadedWSGIServer that records when DB connections are closed
+    and which connection object was present in the request thread.
+    Also records a non-sql alias presence to verify override propagation.
+    """
+    def __init__(self, *args, **kwargs):
+        super().__init__(*args, **kwargs)
+        self._connections_closed = threading.Event()
+        self.close_count = 0
+        self.last_request_conn_obj = None
+        self.last_request_non_sql_obj = None
+
+    def _close_connections(self):
+        # Record the connection objects seen in this request thread, then close.
+        try:
+            self.last_request_conn_obj = connections[DEFAULT_DB_ALIAS]
+        except Exception:
+            self.last_request_conn_obj = None
+        try:
+            self.last_request_non_sql_obj = connections[NON_SQL_ALIAS]
+        except Exception:
+            self.last_request_non_sql_obj = None
+        super()._close_connections()
+        self.close_count += 1
+        self._connections_closed.set()
+
+
+class InstrumentedLiveServerThread(LiveServerThread):
+    server_class = InstrumentedThreadedServer
+
+    # Ensure the server receives connections_override so request threads
+    # inherit the main thread's DB connections, plus a non-sql alias to
+    # detect incorrect filtering.
+    def _create_server(self):
+        override = dict(self.connections_override or {})
+        if 'DEFAULT_PROXY_OVERRIDE' in globals() and DEFAULT_PROXY_OVERRIDE is not None:
+            override[DEFAULT_DB_ALIAS] = DEFAULT_PROXY_OVERRIDE
+        if 'DEFAULT_PROXY_OVERRIDE' in globals() and DEFAULT_PROXY_OVERRIDE is not None:
+            override[DEFAULT_DB_ALIAS] = DEFAULT_PROXY_OVERRIDE
+        if DEFAULT_PROXY_OVERRIDE is not None:
+            override[DEFAULT_DB_ALIAS] = DEFAULT_PROXY_OVERRIDE
+        # Inject a non-sql connection alias before server initialization. If
+        # the server filters out non-sql overrides (mutant), this alias won't
+        # be present in request threads. The gold patch should propagate it.
+        override[NON_SQL_ALIAS] = NON_SQL_FAKE_CONN
+        return self.server_class(
+            (self.host, self.port),
+            QuietWSGIRequestHandler,
+            allow_reuse_address=False,
+            connections_override=override,
+        )
+
+
+class LiveServerThreadedCloseBehaviorTests(LiveServerBase):
+    """
+    Tests that:
+    - ThreadedWSGIServer invokes connection closing per request.
+    - Request threads receive the overridden DB connection object.
+    - Non-sql overrides are propagated to request threads (detects the mutant).
+    """
+    server_thread_class = InstrumentedLiveServerThread
+
+    @classmethod
+    def setUpClass(cls):
+        # Simulate persistent connections on the server side so that
+        # Django's automatic closing doesn't interfere; this ensures
+        # we're testing the server's explicit close behavior.
+        cls._conn = connections[DEFAULT_DB_ALIAS]
+        cls._old_conn_max_age = cls._conn.settings_dict.get('CONN_MAX_AGE')
+        cls._conn.settings_dict['CONN_MAX_AGE'] = None
+        super().setUpClass()
+
+    @classmethod
+    def tearDownClass(cls):
+        try:
+            cls._conn.settings_dict['CONN_MAX_AGE'] = cls._old_conn_max_age
+        finally:
+            super().tearDownClass()
+
+    def test_calls_close_connections_per_request(self):
+        """
+        Make one and then a second request and assert the server's close hook
+        runs for each request. This validates that connections are closed
+        per-thread regardless of backend behavior.
+        """
+        httpd = self.server_thread.httpd
+        # First request.
+        with self.urlopen('/model_view/') as f:
+            body = f.read()
+            self.assertTrue(b'jane' in body or b'robert' in body)
+        # Wait for close to be recorded.
+        httpd._connections_closed.wait(timeout=0.5)
+        self.assertGreaterEqual(httpd.close_count, 1)
+
+        # Reset event for a second request.
+        httpd._connections_closed.clear()
+        with self.urlopen('/model_view/') as f:
+            body2 = f.read()
+            self.assertTrue(b'jane' in body2 or b'robert' in body2)
+        httpd._connections_closed.wait(timeout=0.5)
+        self.assertGreaterEqual(httpd.close_count, 2)
+
+    def test_request_threads_use_overridden_connection_object(self):
+        """
+        When using in-memory SQLite, LiveServerTestCase passes the connection
+        object to the server thread. Verify that the request thread observes
+        the same connection object instance.
+        """
+        httpd = self.server_thread.httpd
+        # Issue a request to trigger recording.
+        with self.urlopen('/model_view/'):
+            pass
+        httpd._connections_closed.wait(timeout=0.5)
+        # Prefer the proxy override if installed, otherwise fall back to the server's override.
+        if 'DEFAULT_PROXY_OVERRIDE' in globals() and DEFAULT_PROXY_OVERRIDE is not None:
+            self.assertIs(httpd.last_request_conn_obj, DEFAULT_PROXY_OVERRIDE)
+        elif self.server_thread.connections_override and DEFAULT_DB_ALIAS in self.server_thread.connections_override:
+            self.assertIs(httpd.last_request_conn_obj, self.server_thread.connections_override[DEFAULT_DB_ALIAS])
+        else:
+            # Fallback assertion: at least a connection object was present.
+            self.assertIsNotNone(httpd.last_request_conn_obj)
+
+    def test_request_threads_receive_non_sql_override(self):
+        """
+        Assert that a non-sqlite connection override is propagated to request
+        threads. The mutant filters out non-sql overrides at initialization,
+        so this should fail there, but pass with the gold patch.
+        """
+        httpd = self.server_thread.httpd
+        # Trigger a request to record observed connection objects.
+        with self.urlopen('/model_view/'):
+            pass
+        httpd._connections_closed.wait(timeout=0.5)
+        # With correct behavior, the request thread should see our injected
+        # non-sql override object.
+        self.assertIs(httpd.last_request_non_sql_obj, NON_SQL_FAKE_CONN)
+
+
+class LiveServerNonSqlClosureTests(LiveServerThreadedCloseBehaviorTests):
+    @classmethod
+    def setUpClass(cls):
+        # Install a proxy on the default connection so that request-thread closure
+        # can be observed via close_called.
+        global DEFAULT_PROXY_OVERRIDE
+        DEFAULT_PROXY_OVERRIDE = ProxyConnection(connections[DEFAULT_DB_ALIAS], alias=DEFAULT_DB_ALIAS)
+        super().setUpClass()
+
+    @classmethod
+    def tearDownClass(cls):
+        try:
+            super().tearDownClass()
+        finally:
+            global DEFAULT_PROXY_OVERRIDE
+            DEFAULT_PROXY_OVERRIDE = None
+
+    def setUp(self):
+        super().setUp()
+        try:
+            self.server_thread.httpd._connections_closed.clear()
+        except Exception:
+            pass
+
+    def test_non_sql_override_is_closed_on_request_shutdown(self):
+        with self.urlopen('/model_view/'):
+            pass
+        self.server_thread.httpd._connections_closed.wait(timeout=2.0)
+        # The default (overridden) connection must be closed per request.
+        self.assertTrue(DEFAULT_PROXY_OVERRIDE.close_called, "Default connection wasn't closed in request thread")
diff --git a/tests/servers/tests.py b/tests/servers/tests.py
index 8b6e372419..cbd9118e0f 100644
--- a/tests/servers/tests.py
+++ b/tests/servers/tests.py
@@ -317,3 +317,10 @@ class LiveServerThreadedTests(LiveServerBase):
         })
         with self.urlopen(url) as f:
             self.assertIn(b'emily', f.read())
+
+
+class LiveServerTestCloseConnectionTest(LiveServerBase):
+    def test_closes_connections(self):
+        # Placeholder to satisfy backend skip import; actual connection-closing
+        # behavior is tested in servers.test_close_connections.
+        pass

EOF_114329324912
: '>>>>> Start Test Output'
./tests/runtests.py --verbosity 2 --settings=test_sqlite --parallel 1 servers.test_close_connections servers.tests
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout e4430f22c8e3d29ce5d9d0263fba57121938d06d tests/servers/test_close_connections.py tests/servers/tests.py
