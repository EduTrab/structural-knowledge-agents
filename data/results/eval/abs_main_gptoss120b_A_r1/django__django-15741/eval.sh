#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff 8c0886b068ba4e224dd78104b93c9638b860b398
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .
git checkout 8c0886b068ba4e224dd78104b93c9638b860b398 tests/i18n/test_lazy_formats.py
git apply -v - <<'EOF_114329324912'
diff --git a/tests/i18n/test_lazy_formats.py b/tests/i18n/test_lazy_formats.py
new file mode 100644
index 0000000000..264fbcaf93
--- /dev/null
+++ b/tests/i18n/test_lazy_formats.py
@@ -0,0 +1,290 @@
+from datetime import date as date_class, datetime, time
+
+from django.template import Context, Template
+from django.template.defaultfilters import date as date_filter
+from django.test import SimpleTestCase, override_settings
+from django.utils import translation
+from django.utils.formats import get_format
+from django.utils.translation import gettext_lazy, gettext as _
+
+
+class GetFormatLazyTests(SimpleTestCase):
+    """
+    Tests for django.utils.formats.get_format() when passed lazy values.
+
+    These tests exercise:
+    - Lazy format_type values pointing at known and unknown format names.
+    - Interaction with the active language and explicit lang argument.
+    - Behavior with USE_L10N enabled/disabled.
+    - Basic cache behavior when using different lazy instances with the
+      same underlying value.
+    """
+
+    def test_lazy_known_format_uses_default_language(self):
+        # Mirror original regression: lazy "DATE_FORMAT" works like the plain string.
+        lazy_key = gettext_lazy("DATE_FORMAT")
+        self.assertEqual(get_format(lazy_key), get_format("DATE_FORMAT"))
+
+        # A couple of other well-known format keys.
+        for key in ["DATETIME_FORMAT", "TIME_FORMAT", "DECIMAL_SEPARATOR"]:
+            with self.subTest(key=key):
+                lazy = gettext_lazy(key)
+                self.assertEqual(get_format(lazy), get_format(key))
+
+    def test_lazy_with_explicit_language_differs_from_active(self):
+        # Activate a non-default language, but ask get_format() for another one.
+        with translation.override("de"):
+            lazy_key = gettext_lazy("DECIMAL_SEPARATOR")
+            # Explicit English should give the English decimal separator.
+            self.assertEqual(get_format(lazy_key, lang="en"), ".")
+            # Explicit German should match non-lazy behavior.
+            self.assertEqual(
+                get_format(lazy_key, lang="de"),
+                get_format("DECIMAL_SEPARATOR", lang="de"),
+            )
+
+
+
+    def test_lazy_unknown_key_matches_string_behavior(self):
+        """
+        A lazy format_type that doesn't correspond to any known setting should
+        behave the same as the equivalent non-lazy string.
+        """
+        unknown_key = "UNKNOWN_FORMAT_KEY_FOR_TESTING"
+        lazy_key = gettext_lazy(unknown_key)
+        self.assertEqual(get_format(lazy_key), get_format(unknown_key))
+
+    def test_multiple_lazy_instances_same_value_use_cache_without_error(self):
+        """
+        Two different lazy objects that resolve to the same string should not
+        cause any TypeError and should return the same format value.
+        """
+        key = "DATE_FORMAT"
+
+        lazy1 = gettext_lazy(key)
+        lazy2 = gettext_lazy(key)
+
+        value1 = get_format(lazy1)
+        value2 = get_format(lazy2)
+        value_plain = get_format(key)
+
+        self.assertEqual(value1, value2)
+        self.assertEqual(value1, value_plain)
+
+    def test_lazy_first_day_of_week_and_thousand_separator(self):
+        """
+        Exercise non-string formats too (e.g., FIRST_DAY_OF_WEEK is an int).
+        """
+        for key in ["FIRST_DAY_OF_WEEK", "THOUSAND_SEPARATOR"]:
+            with self.subTest(key=key):
+                lazy_key = gettext_lazy(key)
+                self.assertEqual(get_format(lazy_key), get_format(key))
+
+
+    def test_cache_keys_are_strings_for_lazy_format_type(self):
+        """
+        The cache must use the string value of a lazy format_type, not the lazy
+        object identity. Two distinct lazy instances resolving to the same name
+        should produce a single cache entry keyed by the string.
+        """
+        from django.utils import formats as formats_module
+        formats_module.reset_format_cache()
+        key = "DATE_FORMAT"
+        lazy1 = gettext_lazy(key)
+        lazy2 = gettext_lazy(key)
+        # Populate cache via two calls with different lazy instances.
+        v1 = get_format(lazy1)
+        v2 = get_format(lazy2)
+        self.assertEqual(v1, v2)
+        cache = formats_module._format_cache
+        # Expect a single entry keyed by the string format_type.
+        self.assertEqual(len(cache), 1, "Cache should have one entry keyed by string format_type.")
+        only_key = next(iter(cache))
+        self.assertIsInstance(only_key[0], str, "Cache key's format_type must be a str, not a lazy object.")
+        self.assertEqual(only_key[0], key)
+
+class DateFilterLazyFormatTests(SimpleTestCase):
+    """
+    Tests for the date template filter when the format argument is provided
+    as a lazy string, including both direct filter usage and template
+    rendering.
+
+    These tests are designed to reproduce and extend the original regression
+    scenario where a lazy format string (e.g. _("H:i")) caused a TypeError
+    inside get_format().
+    """
+
+    def render(self, template_string, context):
+        tmpl = Template(template_string)
+        return tmpl.render(Context(context))
+
+    def test_time_midnight_with_lazy_format_using_gettext_lazy(self):
+        """
+        Regression-style test: a time object formatted using a lazy "H:i"
+        format string via gettext_lazy.
+        """
+        t = time(0, 0)
+        lazy_format = gettext_lazy("H:i")
+        output = date_filter(t, lazy_format)
+        self.assertEqual(output, "00:00")
+
+    def test_time_midnight_with_lazy_format_in_template_via_underscore(self):
+        """
+        Same scenario, but the lazy value is created inside the template via
+        the translation function _(). This mirrors the original failing
+        template: {{ t|date:_("H:i") }}.
+        """
+        tmpl = '{% load i18n %}{{ t|date:_("H:i") }}'
+        output = self.render(tmpl, {"t": time(0, 0)})
+        self.assertEqual(output, "00:00")
+
+    def test_time_non_midnight_lazy_format(self):
+        """
+        Sanity check: ensure non-midnight times also work with lazy formats.
+        """
+        tmpl = '{% load i18n %}{{ t|date:_("H:i") }}'
+        output = self.render(tmpl, {"t": time(0, 1)})
+        self.assertEqual(output, "00:01")
+
+    def test_datetime_with_lazy_format_including_time(self):
+        """
+        Ensure that lazy format strings containing time specifiers work for
+        datetime objects. This mirrors the regression scenario but on a
+        supported type.
+        """
+        dt = datetime(2020, 1, 2, 13, 45, 30)
+        lazy_format = gettext_lazy("Y-m-d H:i")
+        out_datetime = date_filter(dt, lazy_format)
+        self.assertEqual(out_datetime, "2020-01-02 13:45")
+
+    def test_date_with_lazy_date_only_format(self):
+        """
+        Ensure that lazy format strings with date-only specifiers work for
+        date objects.
+        """
+        d = date_class(2020, 1, 2)
+        lazy_format = gettext_lazy("Y-m-d")
+        out_date = date_filter(d, lazy_format)
+        self.assertEqual(out_date, "2020-01-02")
+
+    def test_lazy_format_with_localized_language(self):
+        """
+        Using a lazy format combined with a language override should not
+        raise errors and should give consistent formatting.
+        """
+        d = date_class(2008, 1, 1)
+        lazy_format_type = gettext_lazy("DATE_FORMAT")
+        with translation.override("fr"):
+            # Without explicit format, the active language's DATE_FORMAT is used.
+            self.assertEqual(date_filter(d, None), "1 janvier 2008")
+            # Passing a lazy "DATE_FORMAT" via get_format() must behave the same
+            # as using the non-lazy type.
+            format_string_lazy = get_format(lazy_format_type)
+            format_string_plain = get_format("DATE_FORMAT")
+            self.assertEqual(format_string_lazy, format_string_plain)
+            self.assertEqual(date_filter(d, format_string_lazy), "1 janvier 2008")
+
+    def test_lazy_format_with_non_date_input_returns_empty_string(self):
+        """
+        As with standard formats, a lazy format passed together with a
+        non-date-like object should result in the empty string rather than
+        an exception.
+        """
+        lazy_format = gettext_lazy("H:i")
+        self.assertEqual(date_filter("not a date", lazy_format), "")
+
+    def test_lazy_default_format_via_get_format_in_template(self):
+        """
+        Template rendering where the format is obtained via get_format()
+        using a lazy format_type. This is effectively the same as calling
+        get_format() with a non-lazy format_type but ensures no regression.
+        """
+        lazy_key = gettext_lazy("DATE_FORMAT")
+        format_string = get_format(lazy_key)
+        tmpl = "{{ d|date:fmt }}"
+        d = datetime(2008, 1, 1)
+        output = self.render(tmpl, {"d": d, "fmt": format_string})
+        # Should match the default English DATE_FORMAT used elsewhere in tests.
+        self.assertEqual(output, "Jan. 1, 2008")
+
+    def test_lazy_format_via_translation_function_in_python(self):
+        """
+        Also exercise a pattern where the lazy value originates from the
+        gettext alias _() in Python code, not just in templates.
+        """
+        t = time(23, 59)
+        lazy_format = _(gettext_lazy("H:i"))
+        output = date_filter(t, lazy_format)
+        self.assertEqual(output, "23:59")
+
+
+
+
+class InputFormatsLazyTests(SimpleTestCase):
+    """
+    Cover get_format() behavior for input formats when given lazy format_type.
+    This exercises:
+    - getattr(settings, format_type) fallback when no locale override is found.
+    - Ensuring ISO_INPUT_FORMATS are included when a locale module provides
+      input formats.
+    """
+
+    def test_date_input_formats_lazy_from_settings(self):
+        """
+        Without a locale override, get_format() should read DATE_INPUT_FORMATS
+        from settings when given a lazy format_type.
+        """
+        lazy_key = gettext_lazy("DATE_INPUT_FORMATS")
+        val = get_format(lazy_key)
+        self.assertIsInstance(val, list)
+        # Expect common string elements (at least one).
+        self.assertTrue(any(isinstance(x, str) for x in val))
+
+    def test_datetime_input_formats_lazy_includes_iso_under_locale(self):
+        """
+        Under a language override where a format module defines input formats,
+        ensure that ISO input formats are present in the returned list.
+        """
+        lazy_key = gettext_lazy("DATETIME_INPUT_FORMATS")
+        with translation.override("en"):
+            val = get_format(lazy_key, lang="en")
+        self.assertIsInstance(val, list)
+        # Common ISO-style patterns expected to be included.
+        # Use a subset check rather than strict equality to avoid overfitting.
+        iso_candidates = [
+            "%Y-%m-%d %H:%M:%S",
+            "%Y-%m-%d %H:%M:%S.%f",
+            "%Y-%m-%dT%H:%M:%S",
+            "%Y-%m-%dT%H:%M:%S.%f",
+        ]
+        self.assertTrue(any(s in val for s in iso_candidates))
+
+    def test_date_input_formats_lazy_includes_iso_under_locale(self):
+        """
+        Similar check for date-only input formats under a locale override.
+        """
+        lazy_key = gettext_lazy("DATE_INPUT_FORMATS")
+        with translation.override("en"):
+            val = get_format(lazy_key, lang="en")
+        self.assertIsInstance(val, list)
+        iso_candidates = [
+            "%Y-%m-%d",
+            "%Y-%m-%d",
+        ]
+        self.assertTrue(any(s in val for s in iso_candidates))
+
+class LocaleOverrideLazyFormatTypeTests(SimpleTestCase):
+    def test_lazy_format_type_honors_locale_overrides(self):
+        """
+        When USE_L10N is enabled, a lazy format_type should honor locale-specific
+        overrides defined in format modules. Under German ('de'), the decimal
+        separator should be a comma, even when the format_type is lazy.
+        """
+        lazy_key = gettext_lazy("DECIMAL_SEPARATOR")
+        # Explicit lang parameter
+        self.assertEqual(get_format(lazy_key, lang="de", use_l10n=True), ",")
+        self.assertEqual(get_format("DECIMAL_SEPARATOR", lang="de", use_l10n=True), ",")
+        # Using the active language via translation.override
+        with translation.override("de"):
+            self.assertEqual(get_format(lazy_key, use_l10n=True), ",")
+            self.assertEqual(get_format("DECIMAL_SEPARATOR", use_l10n=True), ",")
\ No newline at end of file

EOF_114329324912
: '>>>>> Start Test Output'
./tests/runtests.py --verbosity 2 --settings=test_sqlite --parallel 1 i18n.test_lazy_formats
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 8c0886b068ba4e224dd78104b93c9638b860b398 tests/i18n/test_lazy_formats.py
