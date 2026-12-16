#!/bin/bash
set -uxo pipefail
source /opt/miniconda3/bin/activate
conda activate testbed
cd /testbed
git config --global --add safe.directory /testbed
cd /testbed
git status
git show
git -c core.fileMode=false diff 212fd67b9f0b4fae6a7c3501fdf1a9a5b2801329
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .[test]
git checkout 212fd67b9f0b4fae6a7c3501fdf1a9a5b2801329 tests/test_posonly_signature_defaults.py
git apply -v - <<'EOF_114329324912'
diff --git a/tests/test_posonly_signature_defaults.py b/tests/test_posonly_signature_defaults.py
new file mode 100644
index 000000000..7319e5fc6
--- /dev/null
+++ b/tests/test_posonly_signature_defaults.py
@@ -0,0 +1,104 @@
+import sys
+import pytest
+from inspect import Parameter
+from sphinx.util import inspect
+
+pytestmark = pytest.mark.skipif(sys.version_info < (3, 8),
+                                reason='python-3.8 or above is required')
+
+def test_signature_from_str_posonly_with_defaults_basic():
+    sig = inspect.signature_from_str('(a, b=0, /, c=1)')
+    assert set(sig.parameters.keys()) == {'a', 'b', 'c'}
+    assert sig.parameters['a'].kind == Parameter.POSITIONAL_ONLY
+    assert sig.parameters['a'].default is Parameter.empty
+    assert sig.parameters['b'].kind == Parameter.POSITIONAL_ONLY
+    assert sig.parameters['b'].default == '0'
+    assert sig.parameters['c'].kind == Parameter.POSITIONAL_OR_KEYWORD
+    assert sig.parameters['c'].default == '1'
+
+def test_signature_from_str_posonly_partial_defaults_alignment():
+    # Only the last N of positionals (posonly + args) get defaults.
+    # Here positionals are: a (no default), b=0, c=1 (all posonly), and d (pos-or-kw; no default).
+    sig = inspect.signature_from_str('(a, b=0, c=1, /, d=2)')
+    assert set(sig.parameters.keys()) == {'a', 'b', 'c', 'd'}
+    assert sig.parameters['a'].kind == Parameter.POSITIONAL_ONLY
+    assert sig.parameters['a'].default is Parameter.empty
+    assert sig.parameters['b'].kind == Parameter.POSITIONAL_ONLY
+    assert sig.parameters['b'].default == '0'
+    assert sig.parameters['c'].kind == Parameter.POSITIONAL_ONLY
+    assert sig.parameters['c'].default == '1'
+    assert sig.parameters['d'].kind == Parameter.POSITIONAL_OR_KEYWORD
+    assert sig.parameters['d'].default == '2'
+
+def test_signature_from_str_all_posonly_with_defaults_only():
+    sig = inspect.signature_from_str('(a=10, b=20, /)')
+    assert set(sig.parameters.keys()) == {'a', 'b'}
+    assert sig.parameters['a'].kind == Parameter.POSITIONAL_ONLY
+    assert sig.parameters['a'].default == '10'
+    assert sig.parameters['b'].kind == Parameter.POSITIONAL_ONLY
+    assert sig.parameters['b'].default == '20'
+
+def test_signature_from_str_posonly_with_annotations_and_expressions():
+    sig = inspect.signature_from_str('(x: int, y: str = "x", z: int = 1+2, /, w: float = 3.14)')
+    assert set(sig.parameters.keys()) == {'x', 'y', 'z', 'w'}
+    assert sig.parameters['x'].kind == Parameter.POSITIONAL_ONLY
+    assert sig.parameters['x'].annotation == 'int'
+    assert sig.parameters['x'].default is Parameter.empty
+
+    assert sig.parameters['y'].kind == Parameter.POSITIONAL_ONLY
+    assert sig.parameters['y'].annotation == 'str'
+    assert sig.parameters['y'].default in ('"x"', "'x'")
+
+    assert sig.parameters['z'].kind == Parameter.POSITIONAL_ONLY
+    assert sig.parameters['z'].annotation == 'int'
+    # Expression defaults should be unparsed text; normalize whitespace for robustness.
+    assert sig.parameters['z'].default.replace(' ', '') == '1+2'
+
+    assert sig.parameters['w'].kind == Parameter.POSITIONAL_OR_KEYWORD
+    assert sig.parameters['w'].annotation == 'float'
+    # Some Python versions may render float literals differently; accept both.
+    assert sig.parameters['w'].default in ('3.14', '3.1400000000000001')
+
+def test_signature_from_str_mixed_posonly_varargs_kwonly_kwargs():
+    sig = inspect.signature_from_str('(a, b=0, /, c=2, *args, d=5, **kwargs)')
+    # Parameter order: posonly a, b; then c; then *args; then kwonly d; then **kwargs
+    assert set(sig.parameters.keys()) == {'a', 'b', 'c', 'args', 'd', 'kwargs'}
+
+    assert sig.parameters['a'].kind == Parameter.POSITIONAL_ONLY
+    assert sig.parameters['a'].default is Parameter.empty
+
+    assert sig.parameters['b'].kind == Parameter.POSITIONAL_ONLY
+    assert sig.parameters['b'].default == '0'
+
+    assert sig.parameters['c'].kind == Parameter.POSITIONAL_OR_KEYWORD
+    assert sig.parameters['c'].default == '2'
+
+    assert sig.parameters['args'].kind == Parameter.VAR_POSITIONAL
+
+    assert sig.parameters['d'].kind == Parameter.KEYWORD_ONLY
+    assert sig.parameters['d'].default == '5'
+
+    assert sig.parameters['kwargs'].kind == Parameter.VAR_KEYWORD
+def test_signature_from_str_no_posonly_defaults_mapping():
+    # No '/' -> no positional-only args; ensure defaults map to positional-or-keyword args
+    sig = inspect.signature_from_str('(a, b=1)')
+    assert set(sig.parameters.keys()) == {'a', 'b'}
+    assert sig.parameters['a'].kind == Parameter.POSITIONAL_OR_KEYWORD
+    assert sig.parameters['a'].default is Parameter.empty
+    assert sig.parameters['b'].kind == Parameter.POSITIONAL_OR_KEYWORD
+    assert sig.parameters['b'].default == '1'
+
+def test_signature_from_str_kwonly_defaults_expressions():
+    # Keyword-only args with defaults including expressions and strings
+    sig = inspect.signature_from_str('(a, /, *, b: int = 1+2, c="y")')
+    assert set(sig.parameters.keys()) == {'a', 'b', 'c'}
+    assert sig.parameters['a'].kind == Parameter.POSITIONAL_ONLY
+    assert sig.parameters['a'].default is Parameter.empty
+
+    assert sig.parameters['b'].kind == Parameter.KEYWORD_ONLY
+    assert sig.parameters['b'].annotation == 'int'
+    assert sig.parameters['b'].default.replace(' ', '') == '1+2'
+
+    assert sig.parameters['c'].kind == Parameter.KEYWORD_ONLY
+    # Accept either single or double quotes depending on unparse behavior
+    assert sig.parameters['c'].default in ('"y"', "'y'")

EOF_114329324912
: '>>>>> Start Test Output'
tox --current-env -epy39 -v -- tests/test_posonly_signature_defaults.py
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 212fd67b9f0b4fae6a7c3501fdf1a9a5b2801329 tests/test_posonly_signature_defaults.py
