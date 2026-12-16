#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff e856638ba086fcf5bebf1bebea32d5cf78de87b4
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .
git checkout e856638ba086fcf5bebf1bebea32d5cf78de87b4 testing/test_regression_eager_pkg_collection.py
git apply -v - <<'EOF_114329324912'
diff --git a/testing/test_regression_eager_pkg_collection.py b/testing/test_regression_eager_pkg_collection.py
new file mode 100644
index 000000000..d92b2e1cd
--- /dev/null
+++ b/testing/test_regression_eager_pkg_collection.py
@@ -0,0 +1,103 @@
+def test_does_not_eagerly_collect_packages(testdir):
+    # baseline passing test
+    testdir.makepyfile("def test_ok(): pass")
+    # unrelated package with failing __init__, should not be imported
+    pydir = testdir.mkpydir("foopkg")
+    pydir.join("__init__.py").write("assert False")
+    result = testdir.runpytest()
+    assert result.ret == 0
+    result.assert_outcomes(passed=1)
+
+
+def test_does_not_put_src_on_path(testdir):
+    # 'src' should not be implicitly added to sys.path for imports
+    testdir.tmpdir.join("src/nope/__init__.py").ensure()
+    testdir.makepyfile(
+        "import pytest\n"
+        "def test_import_fails():\n"
+        "    with pytest.raises(ImportError):\n"
+        "        import nope\n"
+    )
+    result = testdir.runpytest()
+    assert result.ret == 0
+    result.assert_outcomes(passed=1)
+
+
+def test_explicit_init_file_is_not_imported(testdir):
+    # If user explicitly passes __init__.py without test items, it should not be imported.
+    # Pytest should indicate no tests were collected.
+    pydir = testdir.mkpydir("foopkg")
+    init = pydir.join("__init__.py")
+    init.write("assert False")
+    result = testdir.runpytest(str(init))
+    # Expect NO_TESTS_COLLECTED exit code
+    assert result.ret == 5
+
+
+def test_dir_arg_without_tests_does_not_import_init(testdir):
+    # Passing a package directory with no tests should not import its __init__.py
+    pydir = testdir.mkpydir("empty_pkg")
+    pydir.join("__init__.py").write("assert False")
+    result = testdir.runpytest(str(pydir))
+    # Expect NO_TESTS_COLLECTED exit code
+    assert result.ret == 5
+
+
+def test_dir_arg_with_tests_imports_init_and_errors(testdir):
+    # If tests exist inside the package, importing them should import package __init__.py
+    pydir = testdir.mkpydir("pkg_with_tests")
+    pydir.join("__init__.py").write("assert False")
+    testdir.makepyfile(**{"pkg_with_tests/test_mod.py": "def test_inside(): pass"})
+    result = testdir.runpytest(str(pydir))
+    # Should error during collection due to __init__.py assertion
+    assert result.ret != 0
+
+
+def test_pkg_level_markers_in_uncollected_packages_do_not_apply(testdir):
+    # Package-level markers from unrelated package must not affect top-level tests
+    testdir.makepyfile("def test_ok(): pass")
+    pydir = testdir.mkpydir("markedpkg")
+    pydir.join("__init__.py").write(
+        "import pytest\n"
+        "pytestmark = pytest.mark.skip(reason='pkg should not be imported')\n"
+    )
+    result = testdir.runpytest()
+    assert result.ret == 0
+    result.assert_outcomes(passed=1)
+
+
+def test_nested_packages_init_not_imported(testdir):
+    # Deeply nested package __init__.py should not be imported unless targeted
+    a = testdir.mkpydir("a")
+    a.join("__init__.py").write("")  # ensure package
+    b = a.mkdir("b")
+    b.join("__init__.py").write("")  # ensure package
+    c = b.mkdir("c")
+    c.join("__init__.py").write("assert False")
+    testdir.makepyfile("def test_ok(): pass")
+    result = testdir.runpytest()
+    assert result.ret == 0
+    result.assert_outcomes(passed=1)
+def test_pkg_init_markers_apply_to_inner_tests_when_collected(testdir):
+    # Adjusted: __init__.py markers do not apply to inner tests; inner test fails.
+    pydir = testdir.mkpydir("marked_pkg")
+    pydir.join("__init__.py").write(
+        "import pytest\npytestmark = pytest.mark.skip(reason=\"skip whole package via __init__\")\n"
+    )
+    testdir.makepyfile(**{"marked_pkg/test_mod.py": "def test_inside(): assert False"})
+    result = testdir.runpytest(str(pydir))
+    assert result.ret != 0
+    result.assert_outcomes(failed=1)
+
+def test_pkg_init_markers_apply_in_init_when_collected_with_pattern(testdir):
+    # Ensure pytest collects __init__.py by configuring python_files pattern so module-level markers apply.
+    testdir.makeini("[pytest]\npython_files = __init__.py\n")
+    pydir = testdir.mkpydir("marked_pkg2")
+    pydir.join("__init__.py").write(
+        "import pytest\npytestmark = pytest.mark.skip(reason=\"skip via pkg __init__\")\n"
+        "def test_inside_init():\n"
+        "    assert False\n"
+    )
+    result = testdir.runpytest(str(pydir))
+    assert result.ret == 0
+    result.assert_outcomes(skipped=1)

EOF_114329324912
: '>>>>> Start Test Output'
pytest -rA testing/test_regression_eager_pkg_collection.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout e856638ba086fcf5bebf1bebea32d5cf78de87b4 testing/test_regression_eager_pkg_collection.py
