# SPDX-License-Identifier: GPL-2.0-or-later
"""Dependency resolution and packaging guards, without invoking Mach-O tools."""
import importlib.util
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

SPEC = importlib.util.spec_from_file_location('bundle_osmium', Path(__file__).resolve().parents[1] / 'scripts/bundle-osmium.py')
bundler = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(bundler)


class BundleOsmiumTests(unittest.TestCase):
    def test_system_libraries_are_not_copied(self):
        for path in ['/usr/lib/libz.1.dylib', '/System/Library/Frameworks/Foo.framework/Foo']:
            self.assertIsNone(bundler.resolve_dependency(path, Path('/app/bin/osmium'), Path('/app/bin/osmium'), []))
        self.assertFalse(bundler.system_library('/usr/local/lib/example.dylib'))

    def test_relative_rpath_and_symlink_are_resolved(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / 'bin').mkdir(); (root / 'lib').mkdir()
            actual = root / 'lib/libfoo.2.dylib'; actual.touch()
            (root / 'lib/libfoo.dylib').symlink_to(actual.name)
            binary = root / 'bin/osmium'
            self.assertEqual(bundler.resolve_dependency('@rpath/libfoo.dylib', binary, binary, ['@loader_path/../lib']), actual.resolve())
            self.assertEqual(bundler.resolve_dependency('@executable_path/../lib/libfoo.dylib', binary, binary, []), actual.resolve())

    def test_prefix_mapping_isolated_bottle_and_host_paths(self):
        with tempfile.TemporaryDirectory() as directory:
            root=Path(directory).resolve()
            library=root/'opt/boost/lib/libboost.dylib'
            library.parent.mkdir(parents=True);library.touch()
            binary=root/'bin/osmium'
            maps=[('/usr/local',root),('@@HOMEBREW_PREFIX@@',root)]
            for name in ('/usr/local/opt/boost/lib/libboost.dylib','@@HOMEBREW_PREFIX@@/opt/boost/lib/libboost.dylib'):
                self.assertEqual(bundler.resolve_dependency(name,binary,binary,[],maps),library)
            self.assertEqual(bundler.remap_prefix('/usr/local-other/lib/foo',maps),'/usr/local-other/lib/foo')
            with self.assertRaises(RuntimeError):
                bundler.resolve_dependency('/usr/local/opt/boost/lib/missing.dylib',binary,binary,[],maps)

    def test_missing_dependency_fails_closed(self):
        with self.assertRaises(RuntimeError):
            bundler.resolve_dependency('@rpath/missing.dylib', Path('/fake/osmium'), Path('/fake/osmium'), [])

    def test_transitive_cycles_and_dylib_ids(self):
        binary, first, second = map(Path, ['/tool/osmium', '/lib/first.dylib', '/lib/second.dylib'])
        deps = {binary: [str(first)], first: [str(first), str(second)], second: [str(second), str(first)]}
        with patch.object(bundler, 'dependencies', side_effect=lambda path: deps[path]), patch.object(bundler, 'rpaths', return_value=[]), patch.object(bundler, 'resolve_dependency', side_effect=lambda name, *_: Path(name)):
            graph = bundler.collect_graph(binary)
        self.assertEqual(set(graph), {binary, first, second})
        self.assertEqual(graph[first], [(str(second), second)])

    def test_existing_destination_never_overwritten(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory); binary = root / 'osmium'; binary.touch()
            with self.assertRaisesRegex(RuntimeError, 'already exists'):
                bundler.bundle(binary, root, 'arm64')


if __name__ == '__main__':
    unittest.main()
