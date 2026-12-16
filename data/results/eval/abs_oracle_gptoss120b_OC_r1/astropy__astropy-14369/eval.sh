#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff fa4e8d1cd279acf9b24560813c8652494ccd5922
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .[test] --verbose
git checkout fa4e8d1cd279acf9b24560813c8652494ccd5922 astropy/units/tests/test_cds_division_and_ascii_reader.py
git apply -v - <<'EOF_114329324912'
diff --git a/astropy/units/tests/test_cds_division_and_ascii_reader.py b/astropy/units/tests/test_cds_division_and_ascii_reader.py
new file mode 100644
index 000000000..634cd19fb
--- /dev/null
+++ b/astropy/units/tests/test_cds_division_and_ascii_reader.py
@@ -0,0 +1,73 @@
+# Licensed under a 3-clause BSD style license - see LICENSE.rst
+import io
+import pytest
+
+from astropy import units as u
+from astropy.units import format as u_format
+from astropy.io import ascii
+from astropy.table import Table
+
+
+@pytest.mark.parametrize(
+    "strings, unit",
+    [
+        (["km/s/Mpc", "km/(s.Mpc)"], u.km / u.s / u.Mpc),
+        (["/s", "/(s)"], u.s**-1),
+        (["J/s/m/kpc2"], u.J / (u.s * u.m * u.kpc**2)),
+        (["10+3J/m/s/kpc2"], u.Unit(1e3 * u.J / (u.m * u.s * u.kpc**2))),
+        (["1.5×10+11/m", "1.5x10+11/m"], u.Unit(1.5e11 / u.m)),
+        (["km/(s.Mpc2)"], u.km / (u.s * u.Mpc**2)),
+        (["(km/s)/Mpc"], u.km / u.s / u.Mpc),
+    ],
+)
+def test_cds_division_associativity_valid(strings, unit):
+    # Ensure CDS parser handles chained division left-to-right and parentheses correctly.
+    for s in strings:
+        parsed = u_format.CDS.parse(s)
+        assert parsed == unit
+
+
+@pytest.mark.parametrize(
+    "string",
+    [
+        "km/s.Mpc-1",
+        "/s.Mpc",
+        "km//s",
+        "J//s/m",
+        "km/s/ Mpc",  # space in the middle of a token should be invalid for CDS
+    ],
+)
+def test_cds_division_associativity_invalid(string):
+    with pytest.raises(ValueError):
+        u_format.CDS.parse(string)
+
+
+def test_ascii_cds_reader_parses_composite_units_correctly():
+    # Construct an MRT (CDS) table in-memory matching the PR's example to ensure units are parsed correctly.
+    mrt = """Title:
+Authors:
+Table:
+================================================================================
+Byte-by-byte Description of file: tab.txt
+--------------------------------------------------------------------------------
+   Bytes Format Units               Label      Explanations
+--------------------------------------------------------------------------------
+   1- 10 A10    ---                 ID         ID
+  12- 21 F10.5  10+3J/m/s/kpc2      SBCONT     Cont surface brightness
+  23- 32 F10.5  10-7J/s/kpc2        SBLINE     Line surface brightness
+--------------------------------------------------------------------------------
+ID0001     70.99200   38.51040
+ID0002     13.05120   28.19240
+ID0003     3.83610    10.98370
+ID0004     1.99101    6.78822
+ID0005     1.31142    5.01932
+"""
+    tbl = ascii.read(mrt, format="cds")
+    assert isinstance(tbl, Table)
+    # Expect SBCONT: 10+3J/m/s/kpc2 -> 1e3 J/(m s kpc^2) == 1e3 W/(m kpc^2)
+    expected_sbcont = u.Unit(1e3 * u.J / (u.m * u.s * u.kpc**2))
+    # Expect SBLINE: 10-7J/s/kpc2 -> 1e-7 J/(s kpc^2) == 1e-7 W/kpc^2
+    expected_sbline = u.Unit(1e-7 * u.J / (u.s * u.kpc**2))
+    assert tbl["SBCONT"].unit == expected_sbcont
+    assert tbl["SBLINE"].unit == expected_sbline
+

EOF_114329324912
: '>>>>> Start Test Output'
pytest -rA astropy/units/tests/test_cds_division_and_ascii_reader.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout fa4e8d1cd279acf9b24560813c8652494ccd5922 astropy/units/tests/test_cds_division_and_ascii_reader.py
