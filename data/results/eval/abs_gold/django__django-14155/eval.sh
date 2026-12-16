#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff 2f13c476abe4ba787b6cb71131818341911f43cc
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .
git checkout 2f13c476abe4ba787b6cb71131818341911f43cc tests/urlpatterns_reverse/partial_urls_repr_extra.py tests/urlpatterns_reverse/test_partial_repr_extra.py
git apply -v - <<'EOF_114329324912'
diff --git a/tests/urlpatterns_reverse/partial_urls_repr_extra.py b/tests/urlpatterns_reverse/partial_urls_repr_extra.py
new file mode 100644
index 0000000000..27ae0e10c4
--- /dev/null
+++ b/tests/urlpatterns_reverse/partial_urls_repr_extra.py
@@ -0,0 +1,24 @@
+from functools import partial
+from django.urls import path
+from .views import empty_view, view_class_instance
+
+# Partial with positional arguments
+partial_pos = partial(empty_view, 'pos', 123)
+
+# Partial with keyword arguments
+partial_kwargs = partial(empty_view, template_name='tmpl', extra=5)
+
+# Nested partial: a partial of a partial
+partial_nested_deep = partial(partial_kwargs, flag=True)
+
+# Partial of a callable instance (class with __call__)
+partial_callable_instance = partial(view_class_instance, extra='X')
+partial_noargs = partial(empty_view)
+
+urlpatterns = [
+    path('positional/', partial_pos, name='partial_positional'),
+    path('kwargs/', partial_kwargs, name='partial_kwargs'),
+    path('nested_deep/', partial_nested_deep, name='partial_nested_deep'),
+    path('callable_instance/', partial_callable_instance, name='partial_instance'),
+    path('noargs/', partial_noargs, name='partial_noargs'),
+]
diff --git a/tests/urlpatterns_reverse/test_partial_repr_extra.py b/tests/urlpatterns_reverse/test_partial_repr_extra.py
new file mode 100644
index 0000000000..df8cc5588b
--- /dev/null
+++ b/tests/urlpatterns_reverse/test_partial_repr_extra.py
@@ -0,0 +1,76 @@
+import importlib
+from django.test import SimpleTestCase, override_settings
+from django.urls import resolve
+
+class ResolverMatchPartialReprExtraTests(SimpleTestCase):
+    @override_settings(ROOT_URLCONF='urlpatterns_reverse.partial_urls_repr_extra')
+    def test_partial_positional(self):
+        mod = importlib.import_module('urlpatterns_reverse.partial_urls_repr_extra')
+        match = resolve('/positional/')
+        s = repr(match)
+        # Ensure the repr includes the full repr of the partial (with underlying function and bound args).
+        self.assertIn(repr(mod.partial_pos), s)
+        # General checks that avoid strict formatting assumptions.
+        self.assertIn("func=", s)
+        self.assertIn("url_name=", s)
+        self.assertIn("partial_positional", s)
+        self.assertIn("route=", s)
+        self.assertIn("positional/", s)
+
+    @override_settings(ROOT_URLCONF='urlpatterns_reverse.partial_urls_repr_extra')
+    def test_partial_kwargs(self):
+        mod = importlib.import_module('urlpatterns_reverse.partial_urls_repr_extra')
+        s = repr(resolve('/kwargs/'))
+        self.assertIn(repr(mod.partial_kwargs), s)
+        self.assertIn("func=", s)
+        self.assertIn("url_name=", s)
+        self.assertIn("partial_kwargs", s)
+        self.assertIn("route=", s)
+        self.assertIn("kwargs/", s)
+
+    @override_settings(ROOT_URLCONF='urlpatterns_reverse.partial_urls_repr_extra')
+    def test_partial_nested_deep(self):
+        mod = importlib.import_module('urlpatterns_reverse.partial_urls_repr_extra')
+        s = repr(resolve('/nested_deep/'))
+        self.assertIn(repr(mod.partial_nested_deep), s)
+        # Nested partial structure should be visible in a general way.
+        self.assertIn("functools.partial(", s)
+        self.assertIn("url_name=", s)
+        self.assertIn("partial_nested_deep", s)
+        self.assertIn("route=", s)
+        self.assertIn("nested_deep/", s)
+
+    @override_settings(ROOT_URLCONF='urlpatterns_reverse.partial_urls_repr_extra')
+    def test_partial_callable_instance(self):
+        mod = importlib.import_module('urlpatterns_reverse.partial_urls_repr_extra')
+        s = repr(resolve('/callable_instance/'))
+        self.assertIn(repr(mod.partial_callable_instance), s)
+        self.assertIn("func=", s)
+        self.assertIn("url_name=", s)
+        self.assertIn("partial_instance", s)
+        self.assertIn("route=", s)
+        self.assertIn("callable_instance/", s)
+
+    @override_settings(ROOT_URLCONF='urlpatterns_reverse.urls')
+    def test_non_partial_func_path(self):
+        # Use a regular function view to ensure __repr__ uses the dotted path (_func_path).
+        s = repr(resolve('/hardcoded/'))
+        self.assertNotIn('functools.partial(', s)
+        self.assertIn('urlpatterns_reverse.views.empty_view', s)
+        self.assertIn('func=', s)
+        self.assertIn('url_name=', s)
+        self.assertIn('hardcoded', s)
+        self.assertIn('route=', s)
+        self.assertIn('hardcoded', s)
+
+    @override_settings(ROOT_URLCONF='urlpatterns_reverse.partial_urls_repr_extra')
+    def test_partial_noargs(self):
+        mod = importlib.import_module('urlpatterns_reverse.partial_urls_repr_extra')
+        s = repr(resolve('/noargs/'))
+        self.assertIn(repr(mod.partial_noargs), s)
+        self.assertIn('functools.partial(', s)
+        self.assertIn('func=', s)
+        self.assertIn('url_name=', s)
+        self.assertIn('partial_noargs', s)
+        self.assertIn('route=', s)
+        self.assertIn('noargs/', s)

EOF_114329324912
: '>>>>> Start Test Output'
./tests/runtests.py --verbosity 2 --settings=test_sqlite --parallel 1 urlpatterns_reverse.partial_urls_repr_extra urlpatterns_reverse.test_partial_repr_extra
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 2f13c476abe4ba787b6cb71131818341911f43cc tests/urlpatterns_reverse/partial_urls_repr_extra.py tests/urlpatterns_reverse/test_partial_repr_extra.py
