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
git -c core.fileMode=false diff 838e432e3e5519c5383d12018e6c78f8ec7833c1
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .
git checkout 838e432e3e5519c5383d12018e6c78f8ec7833c1 tests/aggregation/test_distinct_case_count.py
git apply -v - <<'EOF_114329324912'
diff --git a/tests/aggregation/test_distinct_case_count.py b/tests/aggregation/test_distinct_case_count.py
new file mode 100644
index 0000000000..79b2bdd265
--- /dev/null
+++ b/tests/aggregation/test_distinct_case_count.py
@@ -0,0 +1,141 @@
+import datetime
+import re
+from decimal import Decimal
+
+from django.db import connection
+from django.db.models import Count, Case, When, Value, Q
+from django.test import TestCase
+from django.test.utils import CaptureQueriesContext
+
+from .models import Author, Book, Publisher
+
+
+class DistinctCaseCountTests(TestCase):
+    @classmethod
+    def setUpTestData(cls):
+        # Minimal dataset mirroring relevant aspects of existing aggregation tests
+        cls.a1 = Author.objects.create(name='Author One', age=40)
+        cls.a2 = Author.objects.create(name='Author Two', age=30)
+        cls.p1 = Publisher.objects.create(name='TestPub', num_awards=0, duration=datetime.timedelta(days=1))
+
+        # Create books with varied pages and ratings to produce duplicates for distinct counting
+        # Ratings: 4.5, 3.0, 4.0, 4.0, 4.0, 5.0
+        # pages > 300 -> include b1(4.5), b2(3.0), b4(4.0), b5(4.0), b6(5.0) => distinct ratings {4.5, 3.0, 4.0, 5.0} = 4
+        cls.b1 = Book.objects.create(
+            isbn='111111111', name='B1', pages=447, rating=4.5, price=Decimal('10.00'),
+            contact=cls.a1, publisher=cls.p1, pubdate=datetime.date(2020, 1, 1)
+        )
+        cls.b2 = Book.objects.create(
+            isbn='222222222', name='B2', pages=528, rating=3.0, price=Decimal('20.00'),
+            contact=cls.a2, publisher=cls.p1, pubdate=datetime.date(2020, 1, 2)
+        )
+        cls.b3 = Book.objects.create(
+            isbn='333333333', name='B3', pages=300, rating=4.0, price=Decimal('30.00'),
+            contact=cls.a1, publisher=cls.p1, pubdate=datetime.date(2020, 1, 3)
+        )
+        cls.b4 = Book.objects.create(
+            isbn='444444444', name='B4', pages=350, rating=4.0, price=Decimal('40.00'),
+            contact=cls.a2, publisher=cls.p1, pubdate=datetime.date(2020, 1, 4)
+        )
+        cls.b5 = Book.objects.create(
+            isbn='555555555', name='B5', pages=1132, rating=4.0, price=Decimal('50.00'),
+            contact=cls.a1, publisher=cls.p1, pubdate=datetime.date(2020, 1, 5)
+        )
+        cls.b6 = Book.objects.create(
+            isbn='666666666', name='B6', pages=946, rating=5.0, price=Decimal('60.00'),
+            contact=cls.a2, publisher=cls.p1, pubdate=datetime.date(2020, 1, 6)
+        )
+
+        # Add at least one author to satisfy ManyToMany usage
+        for b in (cls.b1, cls.b2, cls.b3, cls.b4, cls.b5, cls.b6):
+            b.authors.add(cls.a1)
+
+    def test_count_distinct_case_in_aggregate(self):
+        aggs = Book.objects.aggregate(
+            distinct_ratings=Count(Case(When(pages__gt=300, then='rating')), distinct=True),
+        )
+        self.assertEqual(aggs['distinct_ratings'], 4)
+
+    def test_count_distinct_case_in_annotation(self):
+        qs = Book.objects.annotate(
+            distinct_ratings=Count(Case(When(pages__gt=300, then='rating')), distinct=True),
+        ).order_by('pk')
+        # Per-row annotation: 1 when pages > 300, else 0 (since COUNT over a single row either counts 1 or 0).
+        results = [(b.name, b.pages, b.distinct_ratings) for b in qs]
+        expected = [
+            ('B1', 447, 1),
+            ('B2', 528, 1),
+            ('B3', 300, 0),  # not > 300
+            ('B4', 350, 1),
+            ('B5', 1132, 1),
+            ('B6', 946, 1),
+        ]
+        self.assertEqual(results, expected)
+
+    def test_sql_contains_space_between_distinct_and_case(self):
+        # Ensure the generated SQL uses "DISTINCT " followed by "CASE", not "DISTINCTCASE".
+        with CaptureQueriesContext(connection) as ctx:
+            Book.objects.aggregate(
+                distinct_ratings=Count(Case(When(pages__gt=300, then='rating')), distinct=True),
+            )
+        sqls = [q['sql'] for q in ctx.captured_queries]
+        # Look for 'DISTINCT' followed by at least one whitespace then 'CASE' in a case-insensitive manner.
+        found = any(re.search(r'DISTINCT\s+CASE', sql, re.IGNORECASE) for sql in sqls)
+        self.assertTrue(found, 'Expected SQL to contain "DISTINCT CASE" (with whitespace)')
+        broken = any('DISTINCTCASE' in sql.upper() for sql in sqls)
+        self.assertFalse(broken, 'SQL should not contain "DISTINCTCASE"')
+
+    def test_count_distinct_case_with_null_default(self):
+        # Only pages > 1000 contribute ratings (b5=4.0). Others become NULL and are ignored by COUNT(DISTINCT ...)
+        aggs = Book.objects.aggregate(
+            distinct_big_ratings=Count(
+                Case(When(pages__gt=1000, then='rating'), default=Value(None)),
+                distinct=True
+            ),
+        )
+        self.assertEqual(aggs['distinct_big_ratings'], 1)
+
+    def test_count_distinct_case_constant_values(self):
+        # Distinct over CASE that returns constants ensures two distinct values (0 and 1) appear.
+        aggs = Book.objects.aggregate(
+            distinct_flags=Count(
+                Case(
+                    When(pages__gt=300, then=Value(1)),
+                    default=Value(0)
+                ),
+                distinct=True
+            ),
+        )
+        self.assertEqual(aggs['distinct_flags'], 2)
+
+    def test_count_distinct_field_direct(self):
+        # Control test: distinct on a direct field (no CASE) also returns 4 distinct ratings.
+        aggs = Book.objects.aggregate(distinct_ratings=Count('rating', distinct=True))
+        self.assertEqual(aggs['distinct_ratings'], 4)
+
+    def test_count_distinct_case_with_filter(self):
+        # Filtered aggregate: only consider ratings >= 4.0 among pages > 300.
+        # Expected distinct ratings: {4.0, 4.5, 5.0} => 3
+        aggs = Book.objects.aggregate(
+            distinct_high=Count(
+                Case(When(pages__gt=300, then='rating')),
+                distinct=True,
+                filter=Q(rating__gte=4.0)
+            ),
+        )
+        self.assertEqual(aggs['distinct_high'], 3)
+class NonSQLiteDistinctCaseSQLTests(TestCase):
+    def test_sql_contains_space_for_non_sqlite_vendor(self):
+        # Simulate a non-SQLite backend to ensure DISTINCT always has a trailing space.
+        original_vendor = connection.vendor
+        try:
+            connection.vendor = 'postgresql'
+            qs = Book.objects.annotate(
+                distinct_ratings=Count(Case(When(pages__gt=300, then='rating')), distinct=True),
+            )
+            sql = str(qs.query)
+            # Ensure "DISTINCT " is followed by "CASE", not glued as "DISTINCTCASE".
+            self.assertRegex(sql, re.compile(r'DISTINCT\s+CASE', re.IGNORECASE))
+            self.assertNotIn('DISTINCTCASE', sql.upper())
+        finally:
+            connection.vendor = original_vendor

EOF_114329324912
: '>>>>> Start Test Output'
./tests/runtests.py --verbosity 2 --settings=test_sqlite --parallel 1 aggregation.test_distinct_case_count
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 838e432e3e5519c5383d12018e6c78f8ec7833c1 tests/aggregation/test_distinct_case_count.py
