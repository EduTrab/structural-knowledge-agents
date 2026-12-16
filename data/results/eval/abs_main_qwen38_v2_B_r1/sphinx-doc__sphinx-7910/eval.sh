#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff 27ac10de04697e2372d31db5548e56a7c6d9265d
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .[test]
git checkout 27ac10de04697e2372d31db5548e56a7c6d9265d tests/_decor_mod.py tests/test_ext_napoleon_decorated.py
git apply -v - <<'EOF_114329324912'
diff --git a/tests/_decor_mod.py b/tests/_decor_mod.py
new file mode 100644
index 000000000..651e9c598
--- /dev/null
+++ b/tests/_decor_mod.py
@@ -0,0 +1,15 @@
+
+import functools
+
+def external_decorator_with_wraps(f):
+    @functools.wraps(f)
+    def wrapper(*args, **kwargs):
+        return f(*args, **kwargs)
+    return wrapper
+
+def external_decorator_no_wraps(f):
+    # no functools.wraps; copy docstring to keep has_doc True
+    def wrapper(*args, **kwargs):
+        return f(*args, **kwargs)
+    wrapper.__doc__ = f.__doc__
+    return wrapper
diff --git a/tests/test_ext_napoleon_decorated.py b/tests/test_ext_napoleon_decorated.py
new file mode 100644
index 000000000..f36695979
--- /dev/null
+++ b/tests/test_ext_napoleon_decorated.py
@@ -0,0 +1,85 @@
+
+"""
+Additional tests for sphinx.ext.napoleon to verify behavior with decorated methods,
+especially __init__, ensuring unwrap is used to detect class ownership across modules.
+"""
+
+from unittest import TestCase, mock
+
+from sphinx.ext.napoleon import _skip_member, Config
+from tests import _decor_mod as decor_mod
+
+
+class SampleDecoratedInitWithWraps:
+    @decor_mod.external_decorator_with_wraps
+    def __init__(self):
+        """doc: init with single wraps"""
+        pass
+
+
+class SampleDecoratedInitMultiWraps:
+    @decor_mod.external_decorator_with_wraps
+    @decor_mod.external_decorator_with_wraps
+    def __init__(self):
+        """doc: init with multiple wraps"""
+        pass
+
+
+class SampleDecoratedInitNoWraps:
+    @decor_mod.external_decorator_no_wraps
+    def __init__(self):
+        """doc: init without wraps"""
+        pass
+
+
+class SampleDecoratedSpecialWithWraps:
+    @decor_mod.external_decorator_with_wraps
+    def __str__(self):
+        """doc: special with wraps"""
+        return "x"
+
+
+class SkipMemberDecoratedTest(TestCase):
+    def _assert_skip_behavior(self, what, member, obj, include_config_name, expect_included: bool):
+        skip = True
+        app = mock.Mock()
+        app.config = Config()
+        setattr(app.config, include_config_name, True)
+        result = _skip_member(app, what, member, obj, skip, mock.Mock())
+        if expect_included:
+            # Included means _skip_member returns False (override default skip)
+            self.assertIs(result, False)
+        else:
+            # Not included means napoleon did not override default skip: returns None
+            self.assertIs(result, None)
+
+        # When config is disabled, napoleon should not override: return None
+        setattr(app.config, include_config_name, False)
+        result2 = _skip_member(app, what, member, obj, skip, mock.Mock())
+        self.assertIs(result2, None)
+
+    def test_decorated_init_with_wraps_included(self):
+        self._assert_skip_behavior('class', '__init__',
+                                   SampleDecoratedInitWithWraps.__init__,
+                                   'napoleon_include_init_with_doc',
+                                   expect_included=True)
+
+    def test_decorated_init_multi_wraps_included(self):
+        self._assert_skip_behavior('class', '__init__',
+                                   SampleDecoratedInitMultiWraps.__init__,
+                                   'napoleon_include_init_with_doc',
+                                   expect_included=True)
+
+    def test_decorated_init_no_wraps_not_included(self):
+        # Without functools.wraps, unwrap can't find original; wrapper is defined in a different
+        # module so __globals__ won't contain the class; napoleon should not include it.
+        self._assert_skip_behavior('class', '__init__',
+                                   SampleDecoratedInitNoWraps.__init__,
+                                   'napoleon_include_init_with_doc',
+                                   expect_included=False)
+
+    def test_decorated_special_with_wraps_included(self):
+        self._assert_skip_behavior('class', '__str__',
+                                   SampleDecoratedSpecialWithWraps.__str__,
+                                   'napoleon_include_special_with_doc',
+                                   expect_included=True)

EOF_114329324912
: '>>>>> Start Test Output'
tox --current-env -epy39 -v -- tests/_decor_mod.py tests/test_ext_napoleon_decorated.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 27ac10de04697e2372d31db5548e56a7c6d9265d tests/_decor_mod.py tests/test_ext_napoleon_decorated.py
