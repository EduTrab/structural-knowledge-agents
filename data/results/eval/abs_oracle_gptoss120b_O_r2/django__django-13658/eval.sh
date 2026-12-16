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
git -c core.fileMode=false diff 0773837e15bb632afffb6848a58c59a791008fa1
source /opt/miniconda3/bin/activate
conda activate testbed
python -m pip install -e .
git checkout 0773837e15bb632afffb6848a58c59a791008fa1 tests/admin_scripts/test_execute_from_command_line_progname.py
git apply -v - <<'EOF_114329324912'
diff --git a/tests/admin_scripts/test_execute_from_command_line_progname.py b/tests/admin_scripts/test_execute_from_command_line_progname.py
new file mode 100644
index 0000000000..82a30590f2
--- /dev/null
+++ b/tests/admin_scripts/test_execute_from_command_line_progname.py
@@ -0,0 +1,88 @@
+from unittest import mock
+from django.test import SimpleTestCase
+from django.test.utils import captured_stdout, captured_stderr
+from django.core.management import execute_from_command_line
+
+
+class ExecuteFromCommandLineProgNameTests(SimpleTestCase):
+    def run_and_capture(self, argv, sys_argv_patch):
+        """
+        Helper to run execute_from_command_line() with patched sys.argv and
+        capture both stdout and stderr. Some error paths raise SystemExit,
+        which we swallow since we only care about emitted usage/error text.
+        """
+        with captured_stdout() as out, captured_stderr() as err:
+            with mock.patch('sys.argv', sys_argv_patch):
+                try:
+                    execute_from_command_line(argv)
+                except SystemExit:
+                    # argparse.error() calls sys.exit(), which raises SystemExit.
+                    # We ignore it to inspect captured output.
+                    pass
+        return out.getvalue(), err.getvalue()
+
+    def test_prog_name_from_passed_argv_not_sys_argv(self):
+        """
+        Program name in usage should be derived from the argv passed to
+        execute_from_command_line(), not sys.argv.
+        """
+        args = ['help', 'shell']
+        out, err = self.run_and_capture(['django-admin'] + args, [None] + args)
+        self.assertIn('usage: django-admin shell', out)
+        self.assertEqual(err, '')
+
+    def test_prog_name_main_py_translated_to_python_m_django(self):
+        """
+        If argv[0] is '__main__.py', ManagementUtility maps prog_name to
+        'python -m django'.
+        """
+        args = ['help', 'shell']
+        out, err = self.run_and_capture(['__main__.py'] + args, ['ignored'] + args)
+        self.assertIn('usage: python -m django shell', out)
+        self.assertEqual(err, '')
+
+    def test_prog_name_uses_basename_of_path(self):
+        """
+        If argv[0] is a path, only the basename should appear in usage.
+        """
+        args = ['help', 'shell']
+        out, err = self.run_and_capture(['/usr/bin/django-admin'] + args, ['sys-prog'] + args)
+        self.assertIn('usage: django-admin shell', out)
+        self.assertEqual(err, '')
+
+    
+    def test_preparser_error_uses_custom_prog(self):
+        """
+        Capture the pre-parser's 'prog' by monkeypatching CommandParser.error.
+        It must use the program name derived from the provided argv, not sys.argv.
+        """
+        from django.core.management.base import CommandParser, CommandError
+        captured = {}
+        orig_error = CommandParser.error
+        def patched_error(self_obj, message):
+            # Pre-parser has called_from_command_line=False; capture its prog.
+            if not getattr(self_obj, 'called_from_command_line'):
+                captured['prog'] = self_obj.prog
+                # Mimic original behavior when not called from command line.
+                raise CommandError("Error: %s" % message)
+            # Delegate to original for command-specific parsers (prints usage and exits).
+            return orig_error(self_obj, message)
+        with self.assertRaises(SystemExit):
+            with mock.patch('sys.argv', ['system-cli']):
+                with mock.patch.object(CommandParser, 'error', new=patched_error):
+                    execute_from_command_line(['my-prog', 'shell', '--settings'])
+        # Verify we captured the pre-parser's prog and it matches provided argv[0].
+        self.assertEqual(captured.get('prog'), 'my-prog')
+        self.assertNotEqual(captured.get('prog'), 'system-cli')
+
+
+
+    def test_sys_argv_content_does_not_affect_prog_in_usage(self):
+        """
+        Even if sys.argv is patched to a different program name, the usage
+        should still show the name from the argv passed to execute_from_command_line().
+        """
+        args = ['help', 'shell']
+        out, err = self.run_and_capture(['cli-tool'] + args, ['system-cli'] + args)
+        self.assertIn('usage: cli-tool shell', out)
+        self.assertEqual(err, '')

EOF_114329324912
: '>>>>> Start Test Output'
./tests/runtests.py --verbosity 2 --settings=test_sqlite --parallel 1 admin_scripts.test_execute_from_command_line_progname
SWEBENCH_TEST_EXIT_CODE=$?
: '>>>>> End Test Output'
echo ">>>>> Test Exit Code: $SWEBENCH_TEST_EXIT_CODE"
git checkout 0773837e15bb632afffb6848a58c59a791008fa1 tests/admin_scripts/test_execute_from_command_line_progname.py
