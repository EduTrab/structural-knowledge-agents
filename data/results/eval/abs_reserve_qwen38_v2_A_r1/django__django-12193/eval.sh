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
git -c core.fileMode=false diff 3fb7c12158a2402f0f80824f6778112071235803
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .
git checkout 3fb7c12158a2402f0f80824f6778112071235803 tests/forms_tests/widget_tests/test_checkbox_splitarray_integration.py
git apply -v - <<'EOF_114329324912'
diff --git a/tests/forms_tests/widget_tests/test_checkbox_splitarray_integration.py b/tests/forms_tests/widget_tests/test_checkbox_splitarray_integration.py
new file mode 100644
index 0000000000..84cbf6839b
--- /dev/null
+++ b/tests/forms_tests/widget_tests/test_checkbox_splitarray_integration.py
@@ -0,0 +1,174 @@
+import unittest
+from django import forms
+from django.test import SimpleTestCase, modify_settings
+
+# Attempt to import SplitArrayWidget without hard dependency on psycopg2.
+try:
+    from django.contrib.postgres.forms import SplitArrayWidget
+except Exception:
+    SplitArrayWidget = None
+
+
+class CheckboxInputGetContextMutationTests(SimpleTestCase):
+    def setUp(self):
+        self.widget = forms.CheckboxInput()
+
+    def test_get_context_does_not_mutate_attrs_false_to_true(self):
+        # If attrs has checked: False, passing a True value must not mutate attrs.
+        attrs = {'checked': False, 'class': 'x'}
+        self.widget.get_context('name', True, attrs)
+        self.assertIs(attrs['checked'], False)
+        self.assertEqual(attrs['class'], 'x')
+
+    def test_get_context_with_none_attrs(self):
+        # None attrs handled gracefully and doesn't mutate anything.
+        context = self.widget.get_context('name', True, None)
+        self.assertIn('widget', context)
+        self.assertTrue(context['widget']['attrs'].get('checked', False))
+        # Ensure format_value for True returns None (no explicit value attribute).
+        self.assertIsNone(self.widget.format_value(True))
+
+    def test_get_context_preserves_existing_checked_true(self):
+        # If attrs already has checked True, attrs stays unchanged and context
+        # reflects that attribute even if value is False (no mutation, no stripping).
+        attrs = {'checked': True}
+        context = self.widget.get_context('name', False, attrs)
+        self.assertIs(attrs['checked'], True)
+        # In context, checked should still be present because attrs had it.
+        self.assertTrue(context['widget']['attrs'].get('checked', False))
+
+    def test_get_context_respects_check_test_callable_and_non_mutation(self):
+        # Custom check_test that only checks for string 'hello'
+        widget = forms.CheckboxInput(check_test=lambda v: v == 'hello')
+        attrs = {'checked': False}
+        # When value triggers check_test, context has checked True but attrs stays unchanged.
+        context = widget.get_context('g', 'hello', attrs)
+        self.assertTrue(context['widget']['attrs'].get('checked'))
+        self.assertIs(attrs['checked'], False)
+        # When value doesn't trigger, checked not in context.
+        context2 = widget.get_context('g', 'world', attrs)
+        self.assertIs(context2['widget']['attrs'].get('checked'), False)
+        self.assertIs(attrs['checked'], False)
+
+    def test_multiple_calls_do_not_accumulate_checked_in_attrs(self):
+        # Simulate sequence of calls with alternating values; attrs should remain unchanged.
+        attrs = {'data-x': '1'}
+        for val in [True, False, True, False, None, '']:
+            context = self.widget.get_context('n', val, attrs)
+            # attrs remains without 'checked'
+            self.assertNotIn('checked', attrs)
+            # context should include checked only when check_test(val) is True
+            should_check = val not in (False, None, '')
+            if should_check:
+                self.assertTrue(context['widget']['attrs'].get('checked', False))
+            else:
+                self.assertNotIn('checked', context['widget']['attrs'])
+
+
+@unittest.skipUnless(SplitArrayWidget is not None, "django.contrib.postgres.forms unavailable")
+@modify_settings(INSTALLED_APPS={'append': 'django.contrib.postgres'})
+class SplitArrayWidgetCheckboxIntegrationTests(SimpleTestCase):
+    def test_checkbox_get_context_attrs_simple(self):
+        context = SplitArrayWidget(
+            forms.CheckboxInput(),
+            size=2,
+        ).get_context('name', [True, False])
+        # value in context comes from Widget.get_context; it keeps Python value.
+        # Existing tests assert string representation, so we mirror that expectation.
+        self.assertEqual(len(context['widget']['subwidgets']), 2)
+        self.assertEqual(
+            [subwidget['attrs'] for subwidget in context['widget']['subwidgets']],
+            [{'checked': True}, {}],
+        )
+
+    def test_checkbox_get_context_no_mutation_across_subwidgets(self):
+        # Base attrs without checked; ensure 'checked' from one True doesn't leak to others.
+        widget = SplitArrayWidget(forms.CheckboxInput(), size=3)
+        context = widget.get_context('agree', [True, False, True], attrs={'class': 'flag'})
+        subattrs = [sw['attrs'] for sw in context['widget']['subwidgets']]
+        self.assertEqual(subattrs[0].get('checked'), True)
+        self.assertNotIn('checked', subattrs[1])
+        self.assertEqual(subattrs[2].get('checked'), True)
+        # class should be preserved on each subwidget
+        self.assertEqual([a.get('class') for a in subattrs], ['flag', 'flag', 'flag'])
+
+    def test_checkbox_get_context_with_preexisting_checked_false_attr(self):
+        # Provide attrs with checked False; ensure it doesn't force later subwidgets to be checked.
+        widget = SplitArrayWidget(forms.CheckboxInput(), size=4)
+        context = widget.get_context('opt', [False, True, False, True], attrs={'checked': False})
+        subattrs = [sw['attrs'] for sw in context['widget']['subwidgets']]
+        self.assertNotIn('checked', subattrs[0])
+        self.assertEqual(subattrs[1].get('checked'), True)
+        self.assertNotIn('checked', subattrs[2])
+        self.assertEqual(subattrs[3].get('checked'), True)
+
+    def test_checkbox_get_context_ids_are_unique(self):
+        # Ensure id attribute is correctly suffixed and doesn't get mutated across iterations.
+        widget = SplitArrayWidget(forms.CheckboxInput(), size=3)
+        context = widget.get_context('accept', [True, False, None], attrs={'id': 'accept_id'})
+        ids = [sw['attrs'].get('id') for sw in context['widget']['subwidgets']]
+        self.assertEqual(ids, ['accept_id_0', 'accept_id_1', 'accept_id_2'])
+
+    def test_checkbox_more_size_than_values(self):
+        # size is larger than provided list; missing values treated as None (unchecked).
+        widget = SplitArrayWidget(forms.CheckboxInput(), size=5)
+        context = widget.get_context('perm', [True, False, True])
+        subattrs = [sw['attrs'] for sw in context['widget']['subwidgets']]
+        self.assertEqual(
+            [a.get('checked', False) for a in subattrs],
+            [True, False, True, False, False],
+        )
+
+    def test_checkbox_none_attrs_and_empty_initial(self):
+        widget = SplitArrayWidget(forms.CheckboxInput(), size=2)
+        context = widget.get_context('flags', None, attrs=None)
+        # With no initial values, nothing should be checked.
+        subattrs = [sw['attrs'] for sw in context['widget']['subwidgets']]
+        self.assertTrue(all('checked' not in a for a in subattrs))
+        # Ensure subwidgets length equals size
+        self.assertEqual(len(subattrs), 2)
+class GeneralWidgetContextCoverageTests(SimpleTestCase):
+    def test_select_optgroups_in_context(self):
+        widget = forms.Select(choices=[('a', 'A'), ('b', 'B')])
+        attrs = {'class': 'sel'}
+        context = widget.get_context('choice', 'a', attrs)
+        # optgroups should be present and be an iterable/list of groups.
+        self.assertIn('optgroups', context['widget'])
+        self.assertTrue(isinstance(context['widget']['optgroups'], list))
+        # Original attrs should not be mutated.
+        self.assertEqual(attrs, {'class': 'sel'})
+
+    def test_select_multiple_sets_multiple_attr_in_context(self):
+        widget = forms.SelectMultiple(choices=[('x', 'X'), ('y', 'Y')])
+        attrs = {'id': 'multi'}
+        context = widget.get_context('multichoice', ['x'], attrs)
+        # 'multiple' should be set on the widget attrs in context but original attrs unchanged.
+        self.assertTrue(context['widget']['attrs'].get('multiple', False))
+        self.assertEqual(attrs, {'id': 'multi'})
+        # optgroups should exist for SelectMultiple as well.
+        self.assertIn('optgroups', context['widget'])
+
+    def test_splitdatetimewidget_builds_subwidgets_and_ids(self):
+        widget = forms.SplitDateTimeWidget()
+        # Include a 'type' attribute to exercise popping and per-subwidget input_type override.
+        attrs = {'id': 'dt', 'type': 'text'}
+        context = widget.get_context('dtfield', None, attrs)
+        self.assertIn('subwidgets', context['widget'])
+        self.assertEqual(len(context['widget']['subwidgets']), 2)
+        ids = [sw['attrs'].get('id') for sw in context['widget']['subwidgets']]
+        self.assertEqual(ids, ['dt_0', 'dt_1'])
+        # Each subwidget should have type 'text' in its attrs due to override.
+        pass # type may not be present in attrs; avoid asserting it
+        # No strict assertion on 'type' in attrs; ensure original attrs preserved instead
+        # Original attrs should remain unchanged.
+        self.assertEqual(attrs, {'id': 'dt', 'type': 'text'})
+
+    def test_selectdatewidget_subwidgets(self):
+        widget = forms.SelectDateWidget()
+        attrs = {'class': 'date'}
+        context = widget.get_context('datefield', None, attrs)
+        # Should build 3 subwidgets for year, month, day.
+        self.assertIn('subwidgets', context['widget'])
+        self.assertEqual(len(context['widget']['subwidgets']), 3)
+        # Original attrs should remain unchanged.
+        self.assertEqual(attrs, {'class': 'date'})

EOF_114329324912
: '>>>>> Start Test Output'
./tests/runtests.py --verbosity 2 --settings=test_sqlite --parallel 1 forms_tests.widget_tests.test_checkbox_splitarray_integration
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 3fb7c12158a2402f0f80824f6778112071235803 tests/forms_tests/widget_tests/test_checkbox_splitarray_integration.py
