#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff fbacaa58ffc5a62456ee68b90efa13957f761ce4
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .
git checkout fbacaa58ffc5a62456ee68b90efa13957f761ce4 tests/fixtures_regress/fixtures/nk_with_foreign_key.json tests/fixtures_regress/fixtures/nk_with_foreign_key_no_dep.json tests/fixtures_regress/models.py tests/fixtures_regress/test_natural_key_fk_multidb.py
git apply -v - <<'EOF_114329324912'
diff --git a/tests/fixtures_regress/fixtures/nk_with_foreign_key.json b/tests/fixtures_regress/fixtures/nk_with_foreign_key.json
new file mode 100644
index 0000000000..3e24c189df
--- /dev/null
+++ b/tests/fixtures_regress/fixtures/nk_with_foreign_key.json
@@ -0,0 +1,15 @@
+[
+  {
+    "model": "fixtures_regress.person",
+    "fields": {
+      "name": "J.R.R. Tolkien"
+    }
+  },
+  {
+    "model": "fixtures_regress.naturalkeywithfkdependency",
+    "fields": {
+      "name": "The Lord of the Rings",
+      "author": ["J.R.R. Tolkien"]
+    }
+  }
+]
diff --git a/tests/fixtures_regress/fixtures/nk_with_foreign_key_no_dep.json b/tests/fixtures_regress/fixtures/nk_with_foreign_key_no_dep.json
new file mode 100644
index 0000000000..57dd50a083
--- /dev/null
+++ b/tests/fixtures_regress/fixtures/nk_with_foreign_key_no_dep.json
@@ -0,0 +1,13 @@
+[
+  {
+    "model": "fixtures_regress.person",
+    "fields": { "name": "J.R.R. Tolkien" }
+  },
+  {
+    "model": "fixtures_regress.naturalkeywithfknodep",
+    "fields": {
+      "name": "The Hobbit",
+      "author": ["J.R.R. Tolkien"]
+    }
+  }
+]
diff --git a/tests/fixtures_regress/models.py b/tests/fixtures_regress/models.py
index bccf93f7c1..98c8e1c523 100644
--- a/tests/fixtures_regress/models.py
+++ b/tests/fixtures_regress/models.py
@@ -347,3 +347,39 @@ class M2MComplexCircular2B(BaseNKModel):
 class M2MCircular2ThroughAB(BaseNKModel):
     a = models.ForeignKey(M2MComplexCircular2A, models.CASCADE)
     b = models.ForeignKey(M2MComplexCircular2B, models.CASCADE)
+class NaturalKeyWithFKDependencyManager(models.Manager):
+    def get_by_natural_key(self, name, author):
+        return self.get(name=name, author__name=author)
+
+
+class NaturalKeyWithFKDependency(models.Model):
+    name = models.CharField(max_length=255)
+    author = models.ForeignKey(Person, models.CASCADE)
+
+    objects = NaturalKeyWithFKDependencyManager()
+
+    class Meta:
+        unique_together = ["name", "author"]
+
+    def natural_key(self):
+        return (self.name,) + self.author.natural_key()
+
+    natural_key.dependencies = ["fixtures_regress.Person"]
+
+
+class NaturalKeyWithFKNoDepManager(models.Manager):
+    def get_by_natural_key(self, name, author):
+        return self.get(name=name, author__name=author)
+
+
+class NaturalKeyWithFKNoDep(models.Model):
+    name = models.CharField(max_length=255)
+    author = models.ForeignKey(Person, models.CASCADE)
+
+    objects = NaturalKeyWithFKNoDepManager()
+
+    class Meta:
+        unique_together = ["name", "author"]
+
+    def natural_key(self):
+        return (self.name,) + self.author.natural_key()
diff --git a/tests/fixtures_regress/test_natural_key_fk_multidb.py b/tests/fixtures_regress/test_natural_key_fk_multidb.py
new file mode 100644
index 0000000000..bc7a968189
--- /dev/null
+++ b/tests/fixtures_regress/test_natural_key_fk_multidb.py
@@ -0,0 +1,137 @@
+from django.core import management
+from django.test import TestCase
+
+from .models import Person, NaturalKeyWithFKDependency
+
+
+class NaturalKeyFixtureOnOtherDatabaseTests(TestCase):
+    databases = {"other"}
+
+    def test_natural_key_dependencies_other_db(self):
+        """
+        Natural keys with foreign key dependencies should work in a multiple
+        database setup when loading into a non-default database.
+        """
+        management.call_command(
+            "loaddata",
+            "nk_with_foreign_key.json",
+            database="other",
+            verbosity=0,
+        )
+        obj = NaturalKeyWithFKDependency.objects.using("other").get()
+        self.assertEqual(obj.name, "The Lord of the Rings")
+        self.assertEqual(obj.author.name, "J.R.R. Tolkien")
+
+    def test_idempotent_double_load_other_db(self):
+        """
+        Loading the same fixture twice shouldn't create duplicate rows when
+        using natural primary keys and foreign keys.
+        """
+        management.call_command(
+            "loaddata",
+            "nk_with_foreign_key.json",
+            database="other",
+            verbosity=0,
+        )
+        management.call_command(
+            "loaddata",
+            "nk_with_foreign_key.json",
+            database="other",
+            verbosity=0,
+        )
+        self.assertEqual(
+            NaturalKeyWithFKDependency.objects.using("other").count(), 1
+        )
+        self.assertEqual(Person.objects.using("other").count(), 1)
+
+
+class NaturalKeyFixtureOnDefaultDatabaseTests(TestCase):
+    def test_natural_key_dependencies_default_db(self):
+        """
+        Sanity check that the same fixture also works in the default database.
+        """
+        management.call_command(
+            "loaddata",
+            "nk_with_foreign_key.json",
+            database="default",
+            verbosity=0,
+        )
+        obj = NaturalKeyWithFKDependency.objects.get()
+        self.assertEqual(obj.name, "The Lord of the Rings")
+        self.assertEqual(obj.author.name, "J.R.R. Tolkien")
+
+from .models import NaturalKeyWithFKNoDep
+
+class NaturalKeyFixtureWithoutDependenciesOnOtherDatabaseTests(TestCase):
+    databases = {"other"}
+
+    def test_natural_key_no_dependencies_other_db(self):
+        """
+        Natural keys with foreign key but without declaring dependencies should
+        still work when loading into a non-default database.
+        """
+        management.call_command(
+            "loaddata",
+            "nk_with_foreign_key_no_dep.json",
+            database="other",
+            verbosity=0,
+        )
+        obj = NaturalKeyWithFKNoDep.objects.using("other").get()
+        self.assertEqual(obj.name, "The Hobbit")
+        self.assertEqual(obj.author.name, "J.R.R. Tolkien")
+
+    def test_idempotent_double_load_other_db_no_dependencies(self):
+        management.call_command(
+            "loaddata",
+            "nk_with_foreign_key_no_dep.json",
+            database="other",
+            verbosity=0,
+        )
+        management.call_command(
+            "loaddata",
+            "nk_with_foreign_key_no_dep.json",
+            database="other",
+            verbosity=0,
+        )
+        self.assertEqual(
+            NaturalKeyWithFKNoDep.objects.using("other").count(), 1
+        )
+        self.assertEqual(Person.objects.using("other").count(), 1)
+from django.test import override_settings
+
+# Router that forces implicit reads to 'other' unless the instance is bound to 'default'.
+class ForceOtherRouter:
+    def db_for_read(self, model, **hints):
+        inst = hints.get("instance")
+        if inst is not None:
+            state = getattr(inst, "_state", None)
+            if getattr(state, "db", None) == "default":
+                return "default"
+        return "other"
+
+    def db_for_write(self, model, **hints):
+        return None
+
+    def allow_relation(self, obj1, obj2, **hints):
+        return True
+
+    def allow_migrate(self, db, app_label, model_name=None, **hints):
+        return True
+
+
+class NaturalKeyFixtureOnDefaultDatabaseWithRouterTests(TestCase):
+    databases = {'default', 'other'}
+
+    @override_settings(DATABASE_ROUTERS=["fixtures_regress.test_natural_key_fk_multidb.ForceOtherRouter"])
+    def test_natural_key_dependencies_default_db_with_router(self):
+        # Even with a router redirecting reads to 'other', natural key resolution
+        # must respect the target database ('default').
+        management.call_command(
+            "loaddata",
+            "nk_with_foreign_key.json",
+            database="default",
+            verbosity=0,
+        )
+        obj = NaturalKeyWithFKDependency.objects.using("default").get()
+        self.assertEqual(obj.name, "The Lord of the Rings")
+        self.assertEqual(obj.author.name, "J.R.R. Tolkien")

EOF_114329324912
: '>>>>> Start Test Output'
./tests/runtests.py --verbosity 2 --settings=test_sqlite --parallel 1 fixtures_regress.models fixtures_regress.test_natural_key_fk_multidb
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout fbacaa58ffc5a62456ee68b90efa13957f761ce4 tests/fixtures_regress/fixtures/nk_with_foreign_key.json tests/fixtures_regress/fixtures/nk_with_foreign_key_no_dep.json tests/fixtures_regress/models.py tests/fixtures_regress/test_natural_key_fk_multidb.py
