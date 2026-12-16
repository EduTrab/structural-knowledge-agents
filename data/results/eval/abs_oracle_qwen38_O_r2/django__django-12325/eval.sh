#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
sed -i '/en_US.UTF-8/s/^# //g' /etc/locale.gen && locale-gen
export LANG=en_US.UTF-8
export LANGUAGE=en_US:en
export LC_ALL=en_US.UTF-8
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff 29c126bb349526b5f1cd78facbe9f25906f18563
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .
git checkout 29c126bb349526b5f1cd78facbe9f25906f18563 tests/model_inheritance/test_mti_onetoone_parent_link.py
git apply -v - <<'EOF_114329324912'
diff --git a/tests/model_inheritance/test_mti_onetoone_parent_link.py b/tests/model_inheritance/test_mti_onetoone_parent_link.py
new file mode 100644
index 0000000000..db321c00b7
--- /dev/null
+++ b/tests/model_inheritance/test_mti_onetoone_parent_link.py
@@ -0,0 +1,252 @@
+from django.core.checks import Error
+from django.db import models
+from django.test import SimpleTestCase
+from django.test.utils import isolate_apps
+from django.db.migrations.state import ProjectState, ModelState
+from django.contrib.contenttypes.fields import GenericForeignKey
+
+
+@isolate_apps('model_inheritance')
+class MTIOneToOneParentLinkTests(SimpleTestCase):
+    def test_extra_onetoone_to_parent_checks_pass_and_order_irrelevant(self):
+        class Document(models.Model):
+            class Meta:
+                app_label = 'model_inheritance'
+
+        # Case 1: Extra OneToOne declared before anything else in the child.
+        class Picking(Document):
+            origin = models.OneToOneField(Document, on_delete=models.PROTECT, related_name='picking_origin')
+
+            class Meta:
+                app_label = 'model_inheritance'
+
+        # No model check errors.
+        self.assertEqual(Picking.check(), [])
+
+        # The child's PK is the auto-created parent link to Document, not the extra OneToOne.
+        expected_parent_ptr_name = f"{Document._meta.model_name}_ptr"
+        self.assertEqual(Picking._meta.pk.name, expected_parent_ptr_name)
+        parent_ptr_field = Picking._meta.get_field(expected_parent_ptr_name)
+        self.assertTrue(parent_ptr_field.remote_field.parent_link)
+        origin_field = Picking._meta.get_field('origin')
+        self.assertFalse(origin_field.primary_key)
+
+        # Case 2: Extra OneToOne declared after another normal field to ensure ordering doesn't change behavior.
+        class Picking2(Document):
+            name = models.CharField(max_length=10)
+            origin = models.OneToOneField(Document, on_delete=models.PROTECT, related_name='picking2_origin')
+
+            class Meta:
+                app_label = 'model_inheritance'
+
+        self.assertEqual(Picking2.check(), [])
+        expected_parent_ptr_name2 = f"{Document._meta.model_name}_ptr"
+        self.assertEqual(Picking2._meta.pk.name, expected_parent_ptr_name2)
+        self.assertTrue(Picking2._meta.get_field(expected_parent_ptr_name2).remote_field.parent_link)
+        self.assertFalse(Picking2._meta.get_field('origin').primary_key)
+
+    def test_extra_onetoone_without_related_name_clashes_with_parent_ptr_reverse(self):
+        class Parent(models.Model):
+            class Meta:
+                app_label = 'model_inheritance'
+
+        class Child(Parent):
+            # This O2O creates reverse accessors on Parent that clash with the auto parent link reverse.
+            other_parent = models.OneToOneField(Parent, models.CASCADE)
+
+            class Meta:
+                app_label = 'model_inheritance'
+
+        # Expected reverse accessor/query name clash errors between parent_ptr and other_parent.
+        errors = Child.check()
+        self.assertEqual(len(errors), 4)
+        ids = [e.id for e in errors]
+        self.assertCountEqual(ids, ['fields.E304', 'fields.E305', 'fields.E304', 'fields.E305'])
+        # Each involved field should have both E304 and E305 errors.
+        by_field = {}
+        for e in errors:
+            by_field.setdefault(e.obj.name, set()).add(e.id)
+        self.assertEqual(set(by_field.keys()), {'parent_ptr', 'other_parent'})
+        self.assertEqual(by_field['parent_ptr'], {'fields.E304', 'fields.E305'})
+        self.assertEqual(by_field['other_parent'], {'fields.E304', 'fields.E305'})
+
+    def test_extra_onetoone_with_related_name_avoids_clash_and_checks_pass(self):
+        class Parent(models.Model):
+            class Meta:
+                app_label = 'model_inheritance'
+
+        class Child(Parent):
+            # Provide related_name to avoid reverse name clash on Parent.
+            other_parent = models.OneToOneField(Parent, models.CASCADE, related_name='other_child')
+
+            class Meta:
+                app_label = 'model_inheritance'
+
+        self.assertEqual(Child.check(), [])
+        # PK is the auto-created parent link.
+        expected_parent_ptr_name = f"{Parent._meta.model_name}_ptr"
+        self.assertEqual(Child._meta.pk.name, expected_parent_ptr_name)
+        self.assertTrue(Child._meta.get_field(expected_parent_ptr_name).remote_field.parent_link)
+
+    def test_explicit_parent_link_field_with_additional_onetoone(self):
+        class Place(models.Model):
+            class Meta:
+                app_label = 'model_inheritance'
+
+        class ParkingLot(Place):
+            # Explicit parent link as PK.
+            place = models.OneToOneField(Place, models.CASCADE, parent_link=True, primary_key=True)
+            # Additional non-parent-link OneToOne to the parent model.
+            other_place = models.OneToOneField(Place, models.CASCADE, related_name='other_parking')
+
+            class Meta:
+                app_label = 'model_inheritance'
+
+        self.assertEqual(ParkingLot.check(), [])
+        # PK is the explicitly declared parent link.
+        self.assertEqual(ParkingLot._meta.pk.name, 'place')
+        self.assertTrue(ParkingLot._meta.get_field('place').remote_field.parent_link)
+        self.assertFalse(ParkingLot._meta.get_field('other_place').primary_key)
+
+    def test_migration_state_render_with_parent_link_true(self):
+        # Ensure that when rendering a ProjectState with MTI, the parent link
+        # OneToOne field must have parent_link=True to be correctly recognized
+        # as the PK and parent link.
+        project_state = ProjectState()
+        project_state.add_model(ModelState(
+            app_label="model_inheritance",
+            name="Tag",
+            fields=[
+                ("id", models.AutoField(primary_key=True)),
+                ("name", models.CharField(max_length=100)),
+            ],
+        ))
+        project_state.add_model(ModelState(
+            app_label="model_inheritance",
+            name="SubTag",
+            fields=[
+                ('tag_ptr', models.OneToOneField(
+                    'model_inheritance.Tag',
+                    models.CASCADE,
+                    auto_created=True,
+                    parent_link=True,
+                    primary_key=True,
+                    to_field='id',
+                    serialize=False,
+                )),
+                ("awesome", models.BooleanField(default=False)),
+            ],
+            bases=("model_inheritance.Tag",),
+        ))
+
+        apps = project_state.apps
+        SubTag = apps.get_model("model_inheritance", "SubTag")
+        self.assertEqual(SubTag._meta.pk.name, 'tag_ptr')
+        self.assertTrue(SubTag._meta.get_field('tag_ptr').remote_field.parent_link)
+        # Ensure no auto 'id' was added on SubTag local fields; inherited 'id' from parent may be accessible.
+        local_field_names = {f.name for f in SubTag._meta.local_fields}
+        self.assertNotIn('id', local_field_names)
+        self.assertIn('tag_ptr', local_field_names)
+        self.assertIn('awesome', local_field_names)
+        self.assertEqual(len(local_field_names), 2)
+    def test_proxy_model_base_selection_and_parents_none(self):
+        class AbstractMixin(models.Model):
+            class Meta:
+                abstract = True
+                app_label = 'model_inheritance'
+
+        class BaseModel(models.Model):
+            class Meta:
+                app_label = 'model_inheritance'
+
+        class ProxyModel(AbstractMixin, BaseModel):
+            class Meta:
+                app_label = 'model_inheritance'
+                proxy = True
+
+        # Proxy should resolve a single concrete base and set parents mapping with None.
+        self.assertTrue(ProxyModel._meta.proxy)
+        self.assertIs(ProxyModel._meta.concrete_model, BaseModel._meta.concrete_model)
+        # For proxy models, parents mapping entries have None for the base link field.
+        self.assertIn(BaseModel._meta.concrete_model, ProxyModel._meta.parents)
+        self.assertIsNone(ProxyModel._meta.parents[BaseModel._meta.concrete_model])
+
+    def test_abstract_parent_link_and_private_field_deepcopy(self):
+        class Place(models.Model):
+            class Meta:
+                app_label = 'model_inheritance'
+
+        class AbstractLink(Place):
+            # Define a parent link in an abstract base to be resolved on child.
+            base_place = models.OneToOneField(Place, models.CASCADE, parent_link=True)
+            class Meta:
+                abstract = True
+                app_label = 'model_inheritance'
+
+        class AbstractPrivate(models.Model):
+            # Define a GenericForeignKey (private field) in an abstract base.
+            content_type = models.ForeignKey('contenttypes.ContentType', models.CASCADE)
+            object_id = models.PositiveIntegerField()
+            content_object = GenericForeignKey('content_type', 'object_id')
+            class Meta:
+                abstract = True
+                app_label = 'model_inheritance'
+
+        class Combined(AbstractLink, AbstractPrivate):
+            class Meta:
+                app_label = 'model_inheritance'
+
+        # The parent link to Place should be present and be a deep-copied field on Combined.
+        self.assertIn(Place._meta.concrete_model, Combined._meta.parents)
+        parent_field = Combined._meta.parents[Place._meta.concrete_model]
+        self.assertIsNotNone(parent_field)
+        self.assertTrue(parent_field.remote_field.parent_link)
+        # The field object should not be the same as the one defined on AbstractLink.
+        self.assertNotEqual(id(parent_field), id(AbstractLink._meta.get_field('base_place')))
+
+        # Private field GenericForeignKey should be deep-copied to Combined.
+        # Find content_object in Combined and AbstractPrivate private fields.
+        def get_private_field(model, name):
+            for f in model._meta.private_fields:
+                if f.name == name:
+                    return f
+            return None
+        combined_gfk = get_private_field(Combined, 'content_object')
+        abstract_gfk = get_private_field(AbstractPrivate, 'content_object')
+        self.assertIsNotNone(combined_gfk)
+        self.assertIsNotNone(abstract_gfk)
+        self.assertNotEqual(id(combined_gfk), id(abstract_gfk))
+@isolate_apps('model_inheritance')
+class MTIOneToOneParentLinkPrimaryKeyTests(SimpleTestCase):
+    def test_onetoone_primary_key_to_parent_without_parent_link_not_used_as_parent_link(self):
+        class Parent(models.Model):
+            class Meta:
+                app_label = 'model_inheritance'
+
+        class Child(Parent):
+            # A OneToOne to the parent that is primary_key but NOT a parent_link.
+            # This should NOT be treated as the MTI parent link.
+            special = models.OneToOneField(
+                Parent,
+                models.CASCADE,
+                primary_key=True,
+                related_name='special_child',
+            )
+
+            class Meta:
+                app_label = 'model_inheritance'
+
+        # Sanity: model checks should pass (no reverse accessor clashes due to related_name).
+        self.assertEqual(Child.check(), [])
+        # The declared primary key is 'special'.
+        self.assertEqual(Child._meta.pk.name, 'special')
+        self.assertFalse(Child._meta.get_field('special').remote_field.parent_link)
+        # For MTI, the actual parent link used must be an auto-created parent_ptr field with parent_link=True.
+        expected_parent_ptr_name = f"{Parent._meta.model_name}_ptr"
+        # The auto-created parent_ptr should exist among local fields.
+        local_field_names = {f.name for f in Child._meta.local_fields}
+        self.assertIn(expected_parent_ptr_name, local_field_names)
+        # And _meta.parents mapping should reference a field with parent_link=True (not 'special').
+        parent_field = Child._meta.parents[Parent._meta.concrete_model]
+        self.assertTrue(parent_field.remote_field.parent_link)
+        self.assertNotEqual(parent_field.name, 'special')

EOF_114329324912
: '>>>>> Start Test Output'
./tests/runtests.py --verbosity 2 --settings=test_sqlite --parallel 1 model_inheritance.test_mti_onetoone_parent_link
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 29c126bb349526b5f1cd78facbe9f25906f18563 tests/model_inheritance/test_mti_onetoone_parent_link.py
