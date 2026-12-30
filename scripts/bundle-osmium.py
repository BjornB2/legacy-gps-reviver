#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Bundle a locally installed Osmium and its non-system Mach-O dependencies.

Output contract: DESTINATION/bin/osmium (DESTINATION is the architecture-specific
Resources/runtimes/<arch>/osmium directory). No network or Homebrew commands run.
The manifest records original paths and copied notices; distributors must also
provide corresponding source and satisfy the upstream GPL distribution terms.
"""
import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile


def run(*args):
    return subprocess.check_output([str(a) for a in args], text=True).strip()


def system_library(path):
    return path.startswith(('/usr/lib/', '/System/Library/'))


def dependencies(path):
    return [line.strip().split(' (compatibility version ', 1)[0]
            for line in run('otool', '-L', path).splitlines()[1:] if line.strip()]


def rpaths(path):
    return re.findall(r'cmd LC_RPATH\s+cmdsize \d+\s+path (.*?) \(offset', run('otool', '-l', path))


def expand_path(value, loader, executable):
    return value.replace('@loader_path', str(loader.parent)).replace('@executable_path', str(executable.parent))


def remap_prefix(value, prefix_maps):
    for original, replacement in sorted(prefix_maps, key=lambda pair: len(pair[0]), reverse=True):
        if value == original or value.startswith(original.rstrip('/') + '/'):
            return str(replacement).rstrip('/') + value[len(original.rstrip('/')):]
    return value


def resolve_dependency(value, loader, executable, search_paths, prefix_maps=()):
    if system_library(value):
        return None
    if value.startswith('@rpath/'):
        candidates = [Path(remap_prefix(expand_path(p, loader, executable), prefix_maps)) / value[len('@rpath/'):]
                      for p in search_paths]
    else:
        candidates = [Path(remap_prefix(expand_path(value, loader, executable), prefix_maps))]
    for candidate in candidates:
        if candidate.is_absolute() and candidate.is_file():
            return candidate.resolve()
    raise RuntimeError(f'Cannot resolve {value!r} loaded by {loader}')


def formula_root(path):
    """Find Homebrew formula/version prefix, including symlink-resolved inputs."""
    parts = path.resolve().parts
    if 'Cellar' in parts:
        index = parts.index('Cellar')
        if len(parts) > index + 2:
            return Path(*parts[:index + 3])
    return None


def collect_graph(binary, prefix_maps=()):
    graph = {}
    def visit(path, inherited):
        if path in graph:
            return
        search = [expand_path(value, path, binary) for value in rpaths(path)] + inherited
        edges = []
        graph[path] = edges
        for name in dependencies(path):
            target = resolve_dependency(name, path, binary, search, prefix_maps)
            # otool -L includes a dylib's own LC_ID_DYLIB entry.
            if target == path:
                continue
            if target is not None:
                edges.append((name, target))
                visit(target, search)
    visit(binary, [])
    return graph


def bundle(binary, destination, arch, prefix_maps=()):
    binary = binary.expanduser().resolve(strict=True)
    destination = destination.expanduser().absolute()
    if destination.exists():
        raise RuntimeError(f'Destination already exists: {destination}')
    graph = collect_graph(binary, prefix_maps)
    targets = {binary: Path('bin/osmium')}
    for source in graph:
        if source != binary:
            target = Path('lib') / source.name
            if target in targets.values():
                raise RuntimeError(f'Dependency basename collision: {source.name}')
            targets[source] = target
    for source in graph:
        if arch not in run('lipo', '-archs', source).split():
            raise RuntimeError(f'{source} does not contain requested architecture {arch}')
    destination.parent.mkdir(parents=True, exist_ok=True)
    staging = Path(tempfile.mkdtemp(prefix='.osmium-', dir=destination.parent))
    try:
        inventory = []
        formulae = {}
        for source, relative in targets.items():
            target = staging / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            architectures = run('lipo', '-archs', source).split()
            if len(architectures) > 1:
                run('lipo', source, '-thin', arch, '-output', target)
            else:
                shutil.copy2(source, target)
            target.chmod(target.stat().st_mode | 0o200)
            root = formula_root(source)
            if root:
                formulae[root] = None
            inventory.append({'source': str(source), 'bundled': str(relative),
                              'formula_prefix': str(root) if root else None})
            # Changes invalidate upstream signatures; sign copies after rewriting.
            subprocess.run(['codesign', '--remove-signature', str(target)],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)
        for source, edges in graph.items():
            target = staging / targets[source]
            if source != binary:
                run('install_name_tool', '-id', '@loader_path/' + target.name, target)
            for original, dependency in edges:
                relative = os.path.relpath(targets[dependency], targets[source].parent)
                run('install_name_tool', '-change', original, '@loader_path/' + relative, target)
            for entry in dict.fromkeys(rpaths(target)):
                run('install_name_tool', '-delete_rpath', entry, target)
            remaining = dependencies(target)
            if any(not system_library(item) and not item.startswith('@loader_path/') for item in remaining):
                raise RuntimeError(f'External library references remain in {target}: {remaining}')
            run('codesign', '--force', '--sign', '-', target)
        notices = []
        missing_notices = []
        for root in sorted(formulae):
            label = root.parent.name + '-' + root.name
            files = [p for p in root.iterdir() if p.is_file() and
                     (re.match(r'(?i)^(licen[cs]e|copying|notice|copyright)', p.name)
                      or p.name == 'sbom.spdx.json')]
            if not any(re.match(r'(?i)^(licen[cs]e|copying|notice|copyright)', item.name) for item in files):
                missing_notices.append(str(root))
            for source in sorted(files):
                relative = Path('licenses') / label / source.name
                target = staging / relative
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(source, target)
                notices.append({'source': str(source), 'bundled': str(relative)})
        manifest = {'architecture': arch, 'executable': 'bin/osmium',
                    'files': inventory, 'notices': notices, 'missing_license_notices': missing_notices,
                    'prefix_maps': {old: str(new) for old, new in prefix_maps},
                    'source_obligations': 'Osmium Tool is GPL-3.0-or-later. Supply corresponding source and retain all dependency notices. Original package paths and package metadata are recorded here; these are not a corresponding-source archive.'}
        (staging / 'manifest.json').write_text(json.dumps(manifest, indent=2) + '\n')
        staging.rename(destination)
    except BaseException:
        shutil.rmtree(staging, ignore_errors=True)
        raise
    return destination / 'bin/osmium'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary', type=Path, required=True)
    parser.add_argument('--destination', type=Path, required=True)
    parser.add_argument('--arch', choices=('arm64', 'x86_64'), required=True)
    parser.add_argument('--prefix-map', action='append', default=[], metavar='FROM=TO',
                        help='Resolve an absolute/bottle-placeholder prefix inside an isolated staging root; repeatable')
    args = parser.parse_args()
    prefix_maps=[]
    for value in args.prefix_map:
        if '=' not in value:
            parser.error('--prefix-map requires FROM=TO')
        original,replacement=value.split('=',1)
        if not original or not Path(replacement).is_absolute():
            parser.error('--prefix-map requires a nonempty prefix and absolute replacement')
        prefix_maps.append((original.rstrip('/'),Path(replacement).resolve()))
    try:
        print(bundle(args.binary, args.destination, args.arch, prefix_maps))
    except (OSError, RuntimeError, subprocess.CalledProcessError) as error:
        parser.exit(1, f'bundle-osmium: {error}\n')


if __name__ == '__main__':
    main()
