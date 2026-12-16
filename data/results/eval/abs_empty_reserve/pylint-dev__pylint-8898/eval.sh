#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff 1f8c4d9eb185c16a2c1d881c054f015e1c2eb334
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .
git checkout 1f8c4d9eb185c16a2c1d881c054f015e1c2eb334 tests/config/test_bad_names_rgx_regex_csv.py
git apply -v - <<'EOF_114329324912'
diff --git a/tests/config/test_bad_names_rgx_regex_csv.py b/tests/config/test_bad_names_rgx_regex_csv.py
new file mode 100644
index 000000000..95c389268
--- /dev/null
+++ b/tests/config/test_bad_names_rgx_regex_csv.py
@@ -0,0 +1,113 @@
+# Licensed under the GPL: https://www.gnu.org/licenses/old-licenses/gpl-2.0.html
+# For details: https://github.com/pylint-dev/pylint/blob/main/LICENSE
+
+from __future__ import annotations
+
+import re
+from pathlib import Path
+from typing import Any
+
+import pytest
+from pytest import CaptureFixture
+
+from pylint.testutils._run import _Run as Run
+
+HERE = Path(__file__).parent.absolute()
+REGRTEST_DATA_DIR = HERE / ".." / "regrtest_data"
+EMPTY_MODULE = (REGRTEST_DATA_DIR / "empty.py").resolve()
+
+# Core cases ensuring commas inside quantifier braces do not split entries,
+# while commas between regex entries do split, and whitespace is trimmed.
+CSV_REGEX_COMMA_CASES = [
+    ("foo", ["foo"]),
+    ("foo,bar", ["foo", "bar"]),
+    ("foo, bar", ["foo", "bar"]),
+    ("foo, bar{1,3}", ["foo", "bar{1,3}"]),
+    ("foo{1,3},bar", ["foo{1,3}", "bar"]),
+    ("foo{1,3}, bar{4,5}", ["foo{1,3}", "bar{4,5}"]),
+    (" foo{1,3} , bar , baz{10,20} ", ["foo{1,3}", "bar", "baz{10,20}"]),
+    ("foo{1,3},,bar", ["foo{1,3}", "bar"]),
+    (",foo{1,3},bar,", ["foo{1,3}", "bar"]),
+    ("(foo{1,3}) , [A-Za-z]{2,3}", ["(foo{1,3})", "[A-Za-z]{2,3}"]),
+]
+
+
+@pytest.mark.parametrize("in_string,expected", CSV_REGEX_COMMA_CASES)
+def test_csv_regex_comma_in_quantifier_extended(in_string: str, expected: list[str]) -> None:
+    """Check correct parsing of comma-separated regex when there are commas within
+    quantifier expressions, as well as trimming and ignoring empty entries from bare commas.
+    """
+    r = Run(
+        [str(EMPTY_MODULE), rf"--bad-names-rgx={in_string}"],
+        exit=False,
+    )
+    bad_names_rgxs: list[re.Pattern[Any]] = r.linter.config.bad_names_rgxs
+    actual_patterns = [p.pattern for p in bad_names_rgxs]
+    # Do not rely on ordering here; the issue concerns splitting, not order.
+    assert set(actual_patterns) == set(expected)
+
+
+def test_csv_regex_error_mixed_valid_invalid(capsys: CaptureFixture) -> None:
+    """Ensure we correctly error when one of the comma-separated regex values is invalid,
+    and that commas inside quantifiers don't break splitting.
+    """
+    with pytest.raises(SystemExit):
+        Run(
+            [str(EMPTY_MODULE), r"--bad-names-rgx=(foo{1,}, foo{1,3}})"],
+            exit=False,
+        )
+    output = capsys.readouterr()
+    # Avoid depending on specific regex engine error wording; only assert problematic fragment is present.
+    assert "foo{1,}" in output.err
+
+
+def test_csv_regex_multiple_with_quantifiers_and_spaces() -> None:
+    """Stress test with several entries mixing quantifiers, spaces, and parentheses."""
+    in_string = "  (a{1,2}) , b{2,3} ,  c , d{10,20}  "
+    expected = ["(a{1,2})", "b{2,3}", "c", "d{10,20}"]
+    r = Run(
+        [str(EMPTY_MODULE), rf"--bad-names-rgx={in_string}"],
+        exit=False,
+    )
+    bad_names_rgxs: list[re.Pattern[Any]] = r.linter.config.bad_names_rgxs
+    actual_patterns = [p.pattern for p in bad_names_rgxs]
+    assert set(actual_patterns) == set(expected)
+
+
+def test_csv_regex_many_quantifiers_in_single_entry() -> None:
+    """Ensure multiple quantifiers within the same single entry do not cause splitting."""
+    in_string = r"(foo){1,2}(bar){3,4}baz{5,6}"
+    expected = [in_string]
+    r = Run(
+        [str(EMPTY_MODULE), rf"--bad-names-rgx={in_string}"],
+        exit=False,
+    )
+    bad_names_rgxs: list[re.Pattern[Any]] = r.linter.config.bad_names_rgxs
+    actual_patterns = [p.pattern for p in bad_names_rgxs]
+    assert set(actual_patterns) == set(expected)
+
+
+def test_csv_regex_escaped_braces_with_comma_single_entry() -> None:
+    """Ensure commas inside escaped braces are kept as part of a single regex entry."""
+    in_string = r"\{foo,bar\}"
+    expected = [r"\{foo,bar\}"]
+    r = Run(
+        [str(EMPTY_MODULE), rf"--bad-names-rgx={in_string}"],
+        exit=False,
+    )
+    bad_names_rgxs = r.linter.config.bad_names_rgxs
+    actual_patterns = [p.pattern for p in bad_names_rgxs]
+    assert set(actual_patterns) == set(expected)
+
+
+def test_csv_regex_escaped_braces_literal_with_additional_entry() -> None:
+    """Ensure commas inside escaped braces do not split entries, but commas outside do."""
+    in_string = r"\{foo,bar\},baz"
+    expected = [r"\{foo,bar\}", "baz"]
+    r = Run(
+        [str(EMPTY_MODULE), rf"--bad-names-rgx={in_string}"],
+        exit=False,
+    )
+    bad_names_rgxs = r.linter.config.bad_names_rgxs
+    actual_patterns = [p.pattern for p in bad_names_rgxs]
+    assert set(actual_patterns) == set(expected)

EOF_114329324912
: '>>>>> Start Test Output'
pytest -rA tests/config/test_bad_names_rgx_regex_csv.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 1f8c4d9eb185c16a2c1d881c054f015e1c2eb334 tests/config/test_bad_names_rgx_regex_csv.py
