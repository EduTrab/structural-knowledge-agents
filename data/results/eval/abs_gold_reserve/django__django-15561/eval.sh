#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff 6991880109e35c879b71b7d9d9c154baeec12b89
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .
git checkout 6991880109e35c879b71b7d9d9c154baeec12b89 tests/schema/test_non_db_attrs_noop.py
git apply -v - <<'EOF_114329324912'
diff --git a/tests/schema/test_non_db_attrs_noop.py b/tests/schema/test_non_db_attrs_noop.py
new file mode 100644
index 0000000000..4297e2f407
--- /dev/null
+++ b/tests/schema/test_non_db_attrs_noop.py
@@ -0,0 +1,108 @@
+from django.db import connection, models
+from django.test import TransactionTestCase
+
+
+class Person(models.Model):
+    name = models.CharField(max_length=255)
+    height = models.IntegerField(null=True)
+    bio = models.TextField(null=True)
+
+    class Meta:
+        app_label = "schema"
+
+
+class NonDbAttrsNoopTests(TransactionTestCase):
+    available_apps = ["schema"]
+
+    def test_alter_charfield_add_and_remove_choices_noop(self):
+        old_field = Person._meta.get_field("name")
+        new_field = models.CharField(
+            choices=(("Jane", "Jane"), ("Joe", "Joe")),
+            max_length=255,
+        )
+        new_field.set_attributes_from_name("name")
+        with connection.schema_editor() as editor, self.assertNumQueries(0):
+            editor.alter_field(Person, old_field, new_field, strict=True)
+        with connection.schema_editor() as editor, self.assertNumQueries(0):
+            editor.alter_field(Person, new_field, old_field, strict=True)
+
+    def test_alter_integerfield_choices_noop(self):
+        old_field = Person._meta.get_field("height")
+        new_field = models.IntegerField(
+            null=True, choices=((0, "Zero"), (1, "One"), (2, "Two"))
+        )
+        new_field.set_attributes_from_name("height")
+        with connection.schema_editor() as editor, self.assertNumQueries(0):
+            editor.alter_field(Person, old_field, new_field, strict=True)
+        with connection.schema_editor() as editor, self.assertNumQueries(0):
+            editor.alter_field(Person, new_field, old_field, strict=True)
+
+    def test_alter_textfield_choices_noop(self):
+        old_field = Person._meta.get_field("bio")
+        new_field = models.TextField(
+            null=True,
+            choices=(("short", "Short"), ("long", "Long")),
+        )
+        new_field.set_attributes_from_name("bio")
+        with connection.schema_editor() as editor, self.assertNumQueries(0):
+            editor.alter_field(Person, old_field, new_field, strict=True)
+        with connection.schema_editor() as editor, self.assertNumQueries(0):
+            editor.alter_field(Person, new_field, old_field, strict=True)
+
+    def test_alter_charfield_grouped_choices_and_order_change_noop(self):
+        old_field = Person._meta.get_field("name")
+        grouped_choices_a = (
+            ("Group1", (("A", "A"), ("B", "B"))),
+            ("Group2", (("C", "C"),)),
+        )
+        grouped_choices_b = (
+            ("Group2", (("C", "C"),)),
+            ("Group1", (("B", "B"), ("A", "A"))),
+        )
+        new_field_a = models.CharField(max_length=255, choices=grouped_choices_a)
+        new_field_a.set_attributes_from_name("name")
+        new_field_b = models.CharField(max_length=255, choices=grouped_choices_b)
+        new_field_b.set_attributes_from_name("name")
+        with connection.schema_editor() as editor, self.assertNumQueries(0):
+            editor.alter_field(Person, old_field, new_field_a, strict=True)
+        with connection.schema_editor() as editor, self.assertNumQueries(0):
+            editor.alter_field(Person, new_field_a, new_field_b, strict=True)
+        with connection.schema_editor() as editor, self.assertNumQueries(0):
+            editor.alter_field(Person, new_field_b, old_field, strict=True)
+
+    def test_alter_field_validators_noop(self):
+        old_field = Person._meta.get_field("height")
+
+        def positive(value):
+            if value is not None and value < 0:
+                raise ValueError("must be positive")
+
+        new_field = models.IntegerField(null=True, validators=[positive, lambda x: x])
+        new_field.set_attributes_from_name("height")
+        with connection.schema_editor() as editor, self.assertNumQueries(0):
+            editor.alter_field(Person, old_field, new_field, strict=True)
+        with connection.schema_editor() as editor, self.assertNumQueries(0):
+            editor.alter_field(Person, new_field, old_field, strict=True)
+
+    def test_alter_field_editable_help_text_blank_noop(self):
+        old_field = Person._meta.get_field("name")
+        new_field = models.CharField(
+            max_length=255,
+            editable=False,
+            help_text="updated help text",
+            blank=True,
+        )
+        new_field.set_attributes_from_name("name")
+        with connection.schema_editor() as editor, self.assertNumQueries(0):
+            editor.alter_field(Person, old_field, new_field, strict=True)
+        with connection.schema_editor() as editor, self.assertNumQueries(0):
+            editor.alter_field(Person, new_field, old_field, strict=True)
+
+    def test_alter_field_add_db_column_same_name_noop(self):
+        old_field = Person._meta.get_field("name")
+        new_field = models.CharField(max_length=255, db_column="name")
+        new_field.set_attributes_from_name("name")
+        with connection.schema_editor() as editor, self.assertNumQueries(0):
+            editor.alter_field(Person, old_field, new_field, strict=True)
+        with connection.schema_editor() as editor, self.assertNumQueries(0):
+            editor.alter_field(Person, new_field, old_field, strict=True)

EOF_114329324912
: '>>>>> Start Test Output'
./tests/runtests.py --verbosity 2 --settings=test_sqlite --parallel 1 schema.test_non_db_attrs_noop
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 6991880109e35c879b71b7d9d9c154baeec12b89 tests/schema/test_non_db_attrs_noop.py
