# SPDX-License-Identifier: GPL-2.0-or-later
import os
from pathlib import Path
import shutil
import tempfile
import unittest
from unittest.mock import patch
from runtime_paths import bundled_tool


class RuntimePathsTests(unittest.TestCase):
    def make_tool(self, root, arch, tool):
        binary=root/'runtimes'/arch/tool/'bin'/tool
        binary.parent.mkdir(parents=True,exist_ok=True)
        binary.write_text('#!/bin/sh\nexit 0\n');binary.chmod(0o755)
        return binary

    def test_move_resources_relocates_tools(self):
        with tempfile.TemporaryDirectory() as temporary:
            first=Path(temporary)/'A';second=Path(temporary)/'B'
            for tool in ('java','osmium'):
                self.make_tool(first,'arm64',tool)
            shutil.move(first,second)
            for tool in ('java','osmium'):
                self.assertEqual(bundled_tool(tool,second,'arm64'),str(second/'runtimes/arm64'/tool/'bin'/tool))
                self.assertIsNone(bundled_tool(tool,first,'arm64'))

    def test_missing_native_arch_returns_none_for_developer_fallback(self):
        with tempfile.TemporaryDirectory() as temporary:
            root=Path(temporary)
            self.make_tool(root,'arm64','java')
            self.assertIsNone(bundled_tool('java',root,'x86_64'))
            self.assertIsNone(bundled_tool('java',root,'../../arm64'))
            self.assertIsNone(bundled_tool('osmium',root,'arm64'))

    def test_uses_running_child_architecture(self):
        with tempfile.TemporaryDirectory() as temporary:
            root=Path(temporary)
            expected=self.make_tool(root,'x86_64','osmium')
            with patch('runtime_paths.platform.machine',return_value='x86_64'):
                self.assertEqual(bundled_tool('osmium',root),str(expected))

    def test_non_executable_runtime_allows_fallback(self):
        with tempfile.TemporaryDirectory() as temporary:
            root=Path(temporary);binary=self.make_tool(root,'arm64','java');binary.chmod(0o644)
            self.assertIsNone(bundled_tool('java',root,'arm64'))


if __name__=='__main__':
    unittest.main()
