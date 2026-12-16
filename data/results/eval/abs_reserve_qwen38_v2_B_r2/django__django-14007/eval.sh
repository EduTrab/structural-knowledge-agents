#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff 619f26d2895d121854b1bed1b535d42b722e2eba
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .
git checkout 619f26d2895d121854b1bed1b535d42b722e2eba tests/custom_pk/test_auto_field_converters.py
git apply -v - <<'EOF_114329324912'
diff --git a/tests/custom_pk/test_auto_field_converters.py b/tests/custom_pk/test_auto_field_converters.py
new file mode 100644
index 0000000000..5d61587213
--- /dev/null
+++ b/tests/custom_pk/test_auto_field_converters.py
@@ -0,0 +1,153 @@
+from unittest import mock
+
+from django.db import connection, models
+from django.test import TestCase, skipUnlessDBFeature
+from django.test.utils import isolate_apps
+
+from .fields import MyWrapper
+
+
+class MyAutoIntField(models.BigAutoField):
+    def from_db_value(self, value, expression, connection):
+        if value is None:
+            return None
+        return MyWrapper(value)
+
+    def to_python(self, value):
+        if value is None:
+            return None
+        if isinstance(value, MyWrapper):
+            return value
+        return MyWrapper(value)
+
+    def get_prep_value(self, value):
+        if value is None:
+            return None
+        return int(value.value) if isinstance(value, MyWrapper) else int(value)
+
+
+@isolate_apps('custom_pk')
+class AutoFieldConverterTests(TestCase):
+    class CustomAutoFieldModel(models.Model):
+        id = MyAutoIntField(primary_key=True)
+
+        class Meta:
+            app_label = 'custom_pk'
+
+    def test_create_applies_from_db_value(self):
+        obj = self.CustomAutoFieldModel.objects.create()
+        self.assertIsInstance(obj.id, MyWrapper)
+        self.assertIsInstance(obj.id.value, int)
+
+    def test_save_applies_from_db_value(self):
+        obj = self.CustomAutoFieldModel()
+        obj.save()
+        self.assertIsInstance(obj.id, MyWrapper)
+        self.assertIsInstance(obj.id.value, int)
+
+    @skipUnlessDBFeature('can_return_columns_from_insert')
+    def test_bulk_create_single_applies_from_db_value(self):
+        obj = self.CustomAutoFieldModel()
+        self.CustomAutoFieldModel.objects.bulk_create([obj])
+        self.assertIsInstance(obj.id, MyWrapper)
+        self.assertIsInstance(obj.id.value, int)
+
+    @skipUnlessDBFeature('can_return_rows_from_bulk_insert')
+    def test_bulk_create_multiple_applies_from_db_value(self):
+        objs = [self.CustomAutoFieldModel(), self.CustomAutoFieldModel()]
+        self.CustomAutoFieldModel.objects.bulk_create(objs)
+        for obj in objs:
+            self.assertIsInstance(obj.id, MyWrapper)
+            self.assertIsInstance(obj.id.value, int)
+
+    def test_iterator_uses_chunked_cursor(self):
+        # Ensure that QuerySet.iterator() uses chunked_cursor() through the compiler.
+        with mock.patch.object(connection, 'chunked_cursor', wraps=connection.chunked_cursor) as chunked:
+            # Create some rows.
+            for _ in range(3):
+                self.CustomAutoFieldModel.objects.create()
+            # Consume the iterator to trigger chunked fetch.
+            it = self.CustomAutoFieldModel.objects.iterator(chunk_size=1)
+            next(it)
+            self.assertTrue(chunked.called, "chunked_cursor() should be called for iterator().")
+
+    def test_single_insert_uses_fetch_returned_insert_columns_and_applies_converters(self):
+        # Force backend to report support for returning columns from insert and
+        # simulate no RETURNING clause added by returning an empty SQL fragment.
+        with mock.patch.object(connection.features, 'can_return_columns_from_insert', True), \
+             mock.patch.object(connection.features, 'can_return_rows_from_bulk_insert', False), \
+             mock.patch.object(connection.ops, 'return_insert_columns', side_effect=lambda returning_fields: ('', []), create=True) as ret_cols, \
+             mock.patch.object(connection.ops, 'fetch_returned_insert_columns', return_value=(123,), create=True) as fetch_cols:
+            obj = self.CustomAutoFieldModel.objects.create()
+            # Ensure ops were called and converter applied.
+            self.assertTrue(ret_cols.called, "return_insert_columns should be called.")
+            self.assertTrue(fetch_cols.called, "fetch_returned_insert_columns should be called.")
+            self.assertIsInstance(obj.id, MyWrapper)
+            self.assertEqual(obj.id.value, 123)
+
+    def test_bulk_insert_uses_fetch_returned_insert_rows_and_applies_converters(self):
+        # Force backend to report support for returning rows from bulk insert and
+        # simulate returned rows regardless of actual cursor behavior.
+        with mock.patch.object(connection.features, 'can_return_rows_from_bulk_insert', True), \
+             mock.patch.object(connection.features, 'can_return_columns_from_insert', False), \
+             mock.patch.object(connection.ops, 'fetch_returned_insert_rows', return_value=[(201,), (202,)], create=True) as fetch_rows:
+            objs = [self.CustomAutoFieldModel(), self.CustomAutoFieldModel()]
+            self.CustomAutoFieldModel.objects.bulk_create(objs)
+            self.assertTrue(fetch_rows.called, "fetch_returned_insert_rows should be called.")
+            self.assertIsInstance(objs[0].id, MyWrapper)
+            self.assertIsInstance(objs[1].id, MyWrapper)
+            self.assertEqual(objs[0].id.value, 201)
+            self.assertEqual(objs[1].id.value, 202)
+class ReturningIntField(models.IntegerField):
+    db_returning = True
+
+    def from_db_value(self, value, expression, connection):
+        if value is None:
+            return None
+        return MyWrapper(value)
+
+    def to_python(self, value):
+        if value is None:
+            return None
+        if isinstance(value, MyWrapper):
+            return value
+        return MyWrapper(value)
+
+    def get_prep_value(self, value):
+        if value is None:
+            return None
+        return int(value.value) if isinstance(value, MyWrapper) else int(value)
+
+@isolate_apps('custom_pk')
+class MultipleReturningFieldsConverterTests(TestCase):
+    """
+    Ensure that converters are applied to all returning fields on insert, not
+    only when there is a single returning field.
+    """
+    class CustomModel(models.Model):
+        # Primary key with converter.
+        id = MyAutoIntField(primary_key=True)
+        # Additional field which is also marked as db_returning and uses the same converter.
+        # BigAutoField has db_returning=True by default; for this additional field,
+        # MyAutoIntField inherits from BigAutoField and is also db_returning=True.
+        extra = ReturningIntField()
+
+        class Meta:
+            app_label = 'custom_pk'
+
+    def test_insert_applies_converters_for_multiple_returning_fields(self):
+        """
+        Simulate a backend that returns multiple columns from an INSERT and
+        ensure that from_db_value is applied to each returned value.
+        """
+        # Force backend behavior to use fetch_returned_insert_columns and return two values.
+        with mock.patch.object(connection.features, 'can_return_columns_from_insert', True), \
+             mock.patch.object(connection.features, 'can_return_rows_from_bulk_insert', False), \
+             mock.patch.object(connection.ops, 'return_insert_columns', side_effect=lambda returning_fields: ('', []), create=True), \
+             mock.patch.object(connection.ops, 'fetch_returned_insert_columns', return_value=(321, 654), create=True):
+            obj = self.CustomModel.objects.create(extra=0)
+            # Under correct behavior, both id and extra must be converted using from_db_value.
+            self.assertIsInstance(obj.id, MyWrapper)
+            self.assertEqual(obj.id.value, 321)
+            self.assertIsInstance(obj.extra, MyWrapper)
+            self.assertEqual(obj.extra.value, 654)

EOF_114329324912
: '>>>>> Start Test Output'
./tests/runtests.py --verbosity 2 --settings=test_sqlite --parallel 1 custom_pk.test_auto_field_converters
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 619f26d2895d121854b1bed1b535d42b722e2eba tests/custom_pk/test_auto_field_converters.py
