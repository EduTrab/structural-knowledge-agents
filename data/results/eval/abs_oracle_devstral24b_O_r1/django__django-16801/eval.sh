#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff 3b62d8c83e3e48d2ed61cfa32a61c56d9e030293
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .
git checkout 3b62d8c83e3e48d2ed61cfa32a61c56d9e030293 tests/model_fields/models.py tests/model_fields/test_imagefield_post_init_signals.py
git apply -v - <<'EOF_114329324912'
diff --git a/tests/model_fields/models.py b/tests/model_fields/models.py
index 424a78746d..7d3b5e133f 100644
--- a/tests/model_fields/models.py
+++ b/tests/model_fields/models.py
@@ -469,3 +469,14 @@ class UUIDChild(PrimaryKeyUUIDModel):
 
 class UUIDGrandchild(UUIDChild):
     pass
+
+class PersonWithWidth(models.Model):
+    """
+    Model that defines an ImageField with only width_field.
+    """
+
+    name = models.CharField(max_length=50)
+    mugshot = TestImageField(
+        storage=temp_storage, upload_to="tests", width_field="mugshot_width"
+    )
+    mugshot_width = models.PositiveSmallIntegerField()
diff --git a/tests/model_fields/test_imagefield_post_init_signals.py b/tests/model_fields/test_imagefield_post_init_signals.py
new file mode 100644
index 0000000000..8e5d0c3878
--- /dev/null
+++ b/tests/model_fields/test_imagefield_post_init_signals.py
@@ -0,0 +1,93 @@
+from unittest import skipIf
+
+from django.test import TestCase
+from django.db.models import signals
+
+try:
+    from .models import Image
+except Exception:
+    Image = None
+
+if Image:
+    from .models import (
+        Person,
+        PersonWithHeight,
+        PersonWithHeightAndWidth,
+        PersonDimensionsFirst,
+        PersonTwoImages,
+        AbstractPersonWithHeight,
+    )
+    from .models import PersonWithWidth
+else:
+    # Pillow not available, create dummy classes (tests will be skipped anyway).    class PersonWithWidth: ...
+
+    class Person: ...
+    class PersonWithHeight: ...
+    class PersonWithHeightAndWidth: ...
+    class PersonDimensionsFirst: ...
+    class PersonTwoImages: ...
+    class AbstractPersonWithHeight: ...
+
+def post_init_sender_ids():
+    # Extract sender IDs from the post_init signal's receivers.
+    return [sender_id for (_, sender_id), *_ in signals.post_init.receivers]
+
+@skipIf(Image is None, "Pillow is required to test ImageField")
+class ImageFieldPostInitSignalTests(TestCase):
+    def test_no_dimensions_not_connected(self):
+        # Models with ImageField but no width/height dimension fields should not
+        # have post_init connected for their sender.
+        self.assertNotIn(id(Person), post_init_sender_ids())
+
+    def test_one_dimension_connected(self):
+        # Models with one dimension field should have post_init connected.
+        self.assertIn(id(PersonWithHeight), post_init_sender_ids())
+
+    def test_two_dimensions_connected_after_field(self):
+        # Model defines height/width fields after the ImageField.
+        self.assertIn(id(PersonWithHeightAndWidth), post_init_sender_ids())
+
+    def test_two_dimensions_connected_before_field(self):
+        # Model defines height/width fields before the ImageField.
+        self.assertIn(id(PersonDimensionsFirst), post_init_sender_ids())
+
+    def test_abstract_model_not_connected(self):
+        # Abstract models should not have post_init connected.
+        self.assertNotIn(id(AbstractPersonWithHeight), post_init_sender_ids())
+
+    def test_two_image_fields_connected(self):
+        # Models with multiple ImageFields still connect post_init (at least once)
+        # for the sender. We don't assert the number of connections, only presence.
+        self.assertIn(id(PersonTwoImages), post_init_sender_ids())
+
+    def test_one_dimension_width_connected(self):
+        # Models with width_field only should have post_init connected.
+        self.assertIn(id(PersonWithWidth), post_init_sender_ids())
+@skipIf(Image is None, "Pillow is required to test ImageField")
+class ImageFieldPostInitDeferredTests(TestCase):
+    def test_update_dimensions_noop_on_deferred_field(self):
+        # Create an instance with an image so dimension fields are populated.
+        import os
+        from django.core.files.images import ImageFile
+        img_path = os.path.join(os.path.dirname(__file__), "4x8.png")
+        p = PersonWithHeightAndWidth(name="Joe")
+        with open(img_path, "rb") as fh:
+            p.mugshot.save("mug", ImageFile(fh, name="4x8.png"))
+        # Fetch with the ImageField deferred to simulate the condition where
+        # update_dimension_fields() should early-return without touching it.
+        q = PersonWithHeightAndWidth.objects.defer("mugshot").get(name="Joe")
+        self.assertNotIn("mugshot", q.__dict__)
+        # Capture current dimension fields.
+        old_h, old_w = q.mugshot_height, q.mugshot_width
+        field = PersonWithHeightAndWidth._meta.get_field("mugshot")
+        # Calling update_dimension_fields() should not evaluate the deferred field,
+        # should not perform any DB queries, and should not alter dimensions.
+        with self.assertNumQueries(0):
+            field.update_dimension_fields(q, force=False)
+        self.assertNotIn("mugshot", q.__dict__)
+        self.assertEqual((q.mugshot_height, q.mugshot_width), (old_h, old_w))
+        # Even with force=True, deferred fields should remain untouched.
+        with self.assertNumQueries(0):
+            field.update_dimension_fields(q, force=True)
+        self.assertNotIn("mugshot", q.__dict__)
+        self.assertEqual((q.mugshot_height, q.mugshot_width), (old_h, old_w))

EOF_114329324912
: '>>>>> Start Test Output'
./tests/runtests.py --verbosity 2 --settings=test_sqlite --parallel 1 model_fields.models model_fields.test_imagefield_post_init_signals
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 3b62d8c83e3e48d2ed61cfa32a61c56d9e030293 tests/model_fields/models.py tests/model_fields/test_imagefield_post_init_signals.py
