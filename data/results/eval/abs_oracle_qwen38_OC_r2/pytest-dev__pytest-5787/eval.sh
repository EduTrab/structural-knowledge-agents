#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff 955e54221008aba577ecbaefa15679f6777d3bf8
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .
git checkout 955e54221008aba577ecbaefa15679f6777d3bf8 testing/test_chained_longrepr_serialization.py
git apply -v - <<'EOF_114329324912'
diff --git a/testing/test_chained_longrepr_serialization.py b/testing/test_chained_longrepr_serialization.py
new file mode 100644
index 000000000..dcc376d49
--- /dev/null
+++ b/testing/test_chained_longrepr_serialization.py
@@ -0,0 +1,320 @@
+import pytest
+from _pytest._code.code import ExceptionChainRepr
+from _pytest.reports import TestReport, CollectReport
+from _pytest.reports import _report_to_json, _report_kwargs_from_json
+from _pytest.pathlib import Path
+
+
+@pytest.fixture
+def tw_mock():
+    """Returns a mock terminal writer"""
+    class TWMock:
+        WRITE = object()
+        def __init__(self):
+            self.lines = []
+            self.is_writing = False
+        def sep(self, sep, line=None):
+            self.lines.append((sep, line))
+        def write(self, msg, **kw):
+            self.lines.append((TWMock.WRITE, msg))
+        def line(self, line, **kw):
+            self.lines.append(line)
+        def markup(self, text, **kw):
+            return text
+        def get_write_msg(self, idx):
+            flag, msg = self.lines[idx]
+            assert flag == TWMock.WRITE
+            return msg
+        fullwidth = 80
+    return TWMock()
+
+
+@pytest.mark.parametrize("report_class", [TestReport, CollectReport])
+def test_chained_exceptions_direct_cause(testdir, tw_mock, report_class):
+    """Check serialization/deserialization of report objects containing chained exceptions (direct cause)."""
+    testdir.makepyfile(
+        """
+        def foo():
+            raise ValueError('value error')
+        def test_a():
+            try:
+                foo()
+            except ValueError as e:
+                raise RuntimeError('runtime error') from e
+        if {error_during_import}:
+            test_a()
+        """.format(error_during_import=report_class is CollectReport)
+    )
+
+    reprec = testdir.inline_run()
+    if report_class is TestReport:
+        reports = reprec.getreports("pytest_runtest_logreport")
+        report = next(r for r in reports if getattr(r, "when", None) == "call")
+    else:
+        reports = reprec.getreports("pytest_collectreport")
+        report = next((r for r in reports if r.failed), reports[-1])
+
+    def check_longrepr(longrepr):
+        assert isinstance(longrepr, ExceptionChainRepr)
+        assert len(longrepr.chain) == 2
+        (tb1, fileloc1, desc1), (tb2, fileloc2, desc2) = longrepr.chain
+        s1 = str(tb1)
+        s2 = str(tb2)
+        assert "ValueError('value error')" in s1 or "ValueError: value error" in s1
+        assert "RuntimeError('runtime error')" in s2 or "RuntimeError: runtime error" in s2
+        assert isinstance(desc1, str) and desc1
+        assert desc2 is None
+
+    assert report.failed
+    report.longrepr.addsection("title", "contents", "=")
+    check_longrepr(report.longrepr)
+    assert ("title", "contents", "=") in getattr(report.longrepr, "sections", [])
+
+    data = report._to_json()
+    loaded_report = report_class._from_json(data)
+    assert ("title", "contents", "=") in getattr(loaded_report.longrepr, "sections", [])
+    check_longrepr(loaded_report.longrepr)
+    loaded_report.longrepr.toterminal(tw_mock)
+
+
+@pytest.mark.parametrize("report_class", [TestReport, CollectReport])
+def test_chained_exceptions_during_handling(testdir, tw_mock, report_class):
+    """Check serialization/deserialization when chaining occurs via __context__ (no 'from')."""
+    testdir.makepyfile(
+        """
+        def foo():
+            raise ValueError('v1')
+        def test_a():
+            try:
+                foo()
+            except ValueError:
+                # no 'from', this sets __context__ and should show 'During handling...' message
+                raise TypeError('t2')
+        if {error_during_import}:
+            test_a()
+        """.format(error_during_import=report_class is CollectReport)
+    )
+
+    reprec = testdir.inline_run()
+    if report_class is TestReport:
+        reports = reprec.getreports("pytest_runtest_logreport")
+        report = next(r for r in reports if getattr(r, "when", None) == "call")
+    else:
+        reports = reprec.getreports("pytest_collectreport")
+        report = next((r for r in reports if r.failed), reports[-1])
+
+    assert report.failed
+
+    def check_longrepr(longrepr):
+        assert isinstance(longrepr, ExceptionChainRepr)
+        assert len(longrepr.chain) == 2
+        (tb1, fileloc1, desc1), (tb2, fileloc2, desc2) = longrepr.chain
+        s1 = str(tb1)
+        s2 = str(tb2)
+        assert "ValueError('v1')" in s1 or "ValueError: v1" in s1
+        assert "TypeError('t2')" in s2 or "TypeError: t2" in s2
+        assert isinstance(desc1, str) and desc1
+        assert desc2 is None
+
+    report.longrepr.addsection("A", "B", "-")
+    check_longrepr(report.longrepr)
+    data = report._to_json()
+    loaded_report = report_class._from_json(data)
+    assert ("A", "B", "-") in getattr(loaded_report.longrepr, "sections", [])
+    check_longrepr(loaded_report.longrepr)
+    loaded_report.longrepr.toterminal(tw_mock)
+
+
+@pytest.mark.parametrize("report_class", [TestReport, CollectReport])
+def test_chained_exceptions_multi_level_direct_cause(testdir, tw_mock, report_class):
+    """Multi-level chain using 'from': ValueError -> KeyError -> RuntimeError."""
+    testdir.makepyfile(
+        """
+        def f1():
+            raise ValueError('low')
+        def f2():
+            try:
+                f1()
+            except Exception as e:
+                raise KeyError('mid') from e
+        def test_a():
+            try:
+                f2()
+            except Exception as e2:
+                raise RuntimeError('top') from e2
+        if {error_during_import}:
+            test_a()
+        """.format(error_during_import=report_class is CollectReport)
+    )
+
+    reprec = testdir.inline_run()
+    if report_class is TestReport:
+        reports = reprec.getreports("pytest_runtest_logreport")
+        report = next(r for r in reports if getattr(r, "when", None) == "call")
+    else:
+        reports = reprec.getreports("pytest_collectreport")
+        report = next((r for r in reports if r.failed), reports[-1])
+
+    assert report.failed
+
+    def check_longrepr(longrepr):
+        assert isinstance(longrepr, ExceptionChainRepr)
+        assert len(longrepr.chain) == 3
+        (tb1, _, desc1), (tb2, _, desc2), (tb3, _, desc3) = longrepr.chain
+        s1 = str(tb1)
+        s2 = str(tb2)
+        s3 = str(tb3)
+        assert "ValueError('low')" in s1 or "ValueError: low" in s1
+        assert "KeyError('mid')" in s2 or "KeyError: 'mid'" in s2 or 'KeyError: mid' in s2
+        assert "RuntimeError('top')" in s3 or "RuntimeError: top" in s3
+        assert isinstance(desc1, str) and desc1
+        assert isinstance(desc2, str) and desc2
+        assert desc3 is None
+
+    report.longrepr.addsection("multi", "level", "*")
+    check_longrepr(report.longrepr)
+    data = report._to_json()
+    loaded_report = report_class._from_json(data)
+    assert ("multi", "level", "*") in getattr(loaded_report.longrepr, "sections", [])
+    check_longrepr(loaded_report.longrepr)
+    loaded_report.longrepr.toterminal(tw_mock)
+
+
+def test_non_chained_exception_has_chain_none_and_repr_exception_info(testdir):
+    """Cover chain=None in serialization and ReprExceptionInfo on deserialization."""
+    # First get a real longrepr from a simple failing test
+    reprec = testdir.inline_runsource(
+        """
+        def test_fail():
+            assert 0
+        """
+    )
+    reports = reprec.getreports("pytest_runtest_logreport")
+    rep = next(r for r in reports if getattr(r, "when", None) == "call")
+    assert rep.failed
+    real_lr = rep.longrepr
+    # Create a fake longrepr that has reprtraceback/reprcrash but is NOT an ExceptionChainRepr.
+    class FakeRepr:
+        def __init__(self, reprtraceback, reprcrash):
+            self.sections = []
+            self.reprtraceback = reprtraceback
+            self.reprcrash = reprcrash
+        def toterminal(self, tw):
+            pass
+    class FakeReport:
+        def __init__(self, longrepr):
+            self.longrepr = longrepr
+    fake_report = FakeReport(FakeRepr(real_lr.reprtraceback, real_lr.reprcrash))
+    ser = _report_to_json(fake_report)
+    # Accept either explicit chain=None or absence of the key (implementation detail).
+    assert "longrepr" in ser
+    if "chain" in ser["longrepr"]:
+        assert ser["longrepr"]["chain"] is None
+    else:
+        # normalize to the expected input for current deserializer implementation
+        ser["longrepr"]["chain"] = None
+    # Now exercise deserialization path to ReprExceptionInfo (covers line 474)
+    from _pytest._code.code import ReprExceptionInfo
+    kwargs = _report_kwargs_from_json({"longrepr": ser["longrepr"]})
+    assert isinstance(kwargs["longrepr"], ReprExceptionInfo)
+
+
+def test_reprlocals_roundtrip_with_showlocals(testdir):
+    """Ensure locals are serialized/deserialized (ReprLocals construction)."""
+    reprec = testdir.inline_runsource(
+        """
+        def test_locals():
+            a = 1
+            b = "two"
+            assert False
+        """,
+        "--showlocals",
+    )
+    reports = reprec.getreports("pytest_runtest_logreport")
+    rep = next(r for r in reports if getattr(r, "when", None) == "call")
+    assert rep.failed
+    data = rep._to_json()
+    loaded = TestReport._from_json(data)
+    # at least one entry should have reprlocals reconstructed
+    entries = loaded.longrepr.reprtraceback.reprentries
+    assert any(getattr(e, "reprlocals", None) is not None for e in entries)
+
+
+def test_reprentry_native_roundtrip(testdir):
+    """Ensure native traceback entries are preserved (covers ReprEntryNative branch)."""
+    reprec = testdir.inline_runsource(
+        """
+        def test_native():
+            x = 0
+            assert x
+        """,
+        "--tb=native",
+    )
+    reports = reprec.getreports("pytest_runtest_logreport")
+    rep = next(r for r in reports if getattr(r, "when", None) == "call")
+    assert rep.failed
+    data = rep._to_json()
+    loaded = TestReport._from_json(data)
+    # all entries should be native entries
+    from _pytest._code.code import ReprEntryNative
+    entries = loaded.longrepr.reprtraceback.reprentries
+    assert entries and all(isinstance(e, ReprEntryNative) for e in entries)
+
+
+def test_unserialization_failure_unknown_entry_type(testdir):
+    """Force an unknown entry type to trigger the unserialization failure path."""
+    reprec = testdir.inline_runsource(
+        """
+        def test_fail():
+            assert False
+        """
+    )
+    reports = reprec.getreports("pytest_runtest_logreport")
+    rep = next(r for r in reports if getattr(r, "when", None) == "call")
+    data = rep._to_json()
+    # tamper with type to force failure branch
+    data["longrepr"]["reprtraceback"]["reprentries"][0]["type"] = "Unknown"
+    with pytest.raises((RuntimeError, AssertionError)):
+        TestReport._from_json(data)
+
+
+def test_report_to_json_str_longrepr_and_path_casts(testdir):
+    """Cover:
+    - longrepr object with toterminal but no reprtraceback/reprcrash -> str(longrepr)
+    - path attributes are stringified
+    """
+    class FakeLongRepr:
+        def toterminal(self, tw):  # has toterminal
+            pass
+        def __str__(self):
+            return "custom-longrepr"
+
+    class FakeReport:
+        def __init__(self, longrepr, path1, path2):
+            self.longrepr = longrepr
+            self.path1 = path1
+            self.path2 = path2
+            self.result = "ignored"  # will be set to None
+
+    fake = FakeReport(
+        longrepr=FakeLongRepr(),
+        path1=testdir.tmpdir,               # py.path.local
+        path2=Path(str(testdir.tmpdir)),    # pathlib.Path
+    )
+    data = _report_to_json(fake)
+    assert data["longrepr"] == "custom-longrepr"  # str() branch exercised
+    assert data["path1"] == str(testdir.tmpdir)   # py.path.local cast
+    assert data["path2"] == str(testdir.tmpdir)   # pathlib.Path cast
+    # 'result' may be normalized to None or omitted depending on implementation
+    assert "result" not in data or data["result"] is None
+
+
+def test_report_to_json_passthrough_non_terminal_longrepr():
+    """If longrepr has no toterminal, it is passed through as-is."""
+    class FakeReport:
+        def __init__(self, longrepr):
+            self.longrepr = longrepr
+    lr = ("file.py", 12, "reason")
+    fake = FakeReport(lr)
+    data = _report_to_json(fake)
+    assert data["longrepr"] == lr  # passthrough branch

EOF_114329324912
: '>>>>> Start Test Output'
pytest -rA testing/test_chained_longrepr_serialization.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 955e54221008aba577ecbaefa15679f6777d3bf8 testing/test_chained_longrepr_serialization.py
