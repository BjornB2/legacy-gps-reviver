#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Combine native standalone apps and produce gated, verifiable release candidates.

No network operation occurs unless source packaging or Apple notarization is
explicitly enabled by its corresponding readiness/credential gate. This script
never publishes, installs Rosetta, opens UI, or contacts a GPS.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile

PROJECT = Path(__file__).resolve().parent.parent
APP_NAME = 'Legacy GPS Reviver.app'
ARCHITECTURES = ['arm64', 'x86_64']


def command(arguments, **kwargs):
    return subprocess.run([str(value) for value in arguments], check=True, **kwargs)


def digest(path):
    result = hashlib.sha256()
    with path.open('rb') as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b''):
            result.update(chunk)
    return result.hexdigest()


def inventory(directory, pattern):
    """Compare complete relative file sets, rather than only common filenames."""
    result = {}
    for path in directory.rglob(pattern):
        if path.is_file():
            if not path.resolve().is_relative_to(directory.resolve()):
                raise ValueError('Shared compiler/backend file escapes its resource directory')
            result[str(path.relative_to(directory))] = digest(path)
    if not result:
        raise ValueError(f'Missing shared resources matching {pattern}')
    return result


def read_input(app, architecture, version):
    if not app.is_dir() or app.suffix != '.app':
        raise ValueError(f'Missing {architecture} input app')
    info = plistlib.loads((app / 'Contents/Info.plist').read_bytes())
    if info.get('CFBundleShortVersionString') != version:
        raise ValueError(f'{architecture} app version differs from requested version')
    name = info.get('CFBundleExecutable')
    if not isinstance(name, str) or Path(name).name != name or name in ('.', '..'):
        raise ValueError('Invalid app executable name')
    resources = app / 'Contents/Resources'
    runtime = json.loads((resources / 'Runtime.json').read_text())
    if runtime.get('distribution') != 'standalone' or architecture not in runtime.get('architectures', []):
        raise ValueError(f'{architecture} input must be a standalone app with its native runtime')
    if not (resources / 'runtimes' / architecture).is_dir():
        raise ValueError(f'Missing {architecture} runtime directory')
    executable = app / 'Contents/MacOS' / name
    arches = command(['/usr/bin/lipo', '-archs', executable], capture_output=True, text=True).stdout.split()
    if architecture not in arches:
        raise ValueError(f'{architecture} input executable lacks its native slice')
    return info, executable, arches


def extract_slice(executable, architecture, arches, destination):
    # lipo -thin rejects an already-thin input; retain it unchanged in that case.
    if len(arches) == 1:
        shutil.copy2(executable, destination)
    else:
        command(['/usr/bin/lipo', executable, '-thin', architecture, '-output', destination])


def source_package(app, output, version):
    lock = json.loads((PROJECT / 'packaging/source-lock.json').read_text())
    if lock.get('distribution_ready') is not True:
        return False, ['Corresponding-source distribution is not ready.', *lock.get('blockers', [])]
    script = PROJECT / 'scripts/package-sources.py'
    if not script.is_file():
        return False, ['Corresponding-source packaging script is unavailable.']
    result = subprocess.run([sys.executable, str(script), '--app', str(app), '--output', str(output), '--version', version])
    report = output / 'source-validation.json'
    archive = output / 'Sources.tar.gz'
    if result.returncode or not report.is_file():
        return False, ['Corresponding-source packaging or validation failed.']
    ready = json.loads(report.read_text()).get('valid') is True
    ready = ready and archive.is_file() and not archive.is_symlink() and archive.stat().st_size > 0
    return ready, [] if ready else ['Corresponding-source archive is missing or unverified.']


def notarize(app, temporary, identity):
    names = ['REVIVER_NOTARY_KEY_FILE', 'REVIVER_NOTARY_KEY_ID', 'REVIVER_NOTARY_ISSUER']
    values = [os.environ.get(name, '') for name in names]
    if not any(values):
        return False
    if not all(values):
        raise ValueError('Notarization requires all three REVIVER_NOTARY_* credentials')
    if identity == '-':
        raise ValueError('Notarization requires a Developer ID signing identity')
    key, key_id, issuer = values
    if not Path(key).is_file():
        raise ValueError('Notarization API key file is missing')
    archive = temporary / 'notarization-submission.zip'
    command(['/usr/bin/ditto', '-c', '-k', '--sequesterRsrc', '--keepParent', app, archive])
    result = command(['/usr/bin/xcrun', 'notarytool', 'submit', archive, '--key', key,
                      '--key-id', key_id, '--issuer', issuer, '--wait', '--output-format', 'json'],
                     capture_output=True, text=True)
    response = json.loads(result.stdout)
    if response.get('status') != 'Accepted':
        raise RuntimeError('Apple notarization did not return Accepted')
    command(['/usr/bin/xcrun', 'stapler', 'staple', app])
    command(['/usr/bin/xcrun', 'stapler', 'validate', app])
    return True


def validate_architectures(app, output):
    checks = {}
    for architecture in ARCHITECTURES:
        report = output / f'validation-{architecture}.json'
        result = subprocess.run([sys.executable, str(PROJECT / 'scripts/validate-release.py'),
                                 '--app', str(app), '--arch', architecture, '--output', str(report)])
        checks[architecture] = bool(result.returncode == 0 and report.is_file()
                                    and json.loads(report.read_text()).get('valid') is True)
    return checks


def install_notes(notarized, signed):
    if notarized:
        opening = 'This package is Developer ID signed and notarized by Apple.\n'
    elif signed:
        opening = 'This candidate is signed but is NOT notarized by Apple.\n'
    else:
        opening = 'This release uses an ad hoc signature and is NOT notarized by Apple.\n'
    return (opening + '\nDrag Legacy GPS Reviver.app to Applications. No Homebrew, Python, Java or Osmium installation is needed.\n'
            '\nIf macOS blocks opening this app, try opening it once, then open System Settings > Privacy & Security. '
            'Choose Open Anyway for Legacy GPS Reviver and confirm only if you trust this release. '
            'Do not disable Gatekeeper globally.\n'
            '\nUse the SHA256SUMS.txt published with this release to check downloaded files. '
            'See the repository README for tested GPS compatibility and backup instructions.\n')


def assemble(arm64, intel, output, version):
    inputs = {'arm64': arm64.resolve(), 'x86_64': intel.resolve()}
    output = output.expanduser().absolute()
    if output.exists() and (not output.is_dir() or any(output.iterdir())):
        raise ValueError('Output directory must be absent or empty; existing candidates are never overwritten')
    for app in inputs.values():
        if output.resolve().is_relative_to(app):
            raise ValueError('Output directory must be outside the input apps')
    metadata = {arch: read_input(app, arch, version) for arch, app in inputs.items()}
    if metadata['arm64'][0]['CFBundleExecutable'] != metadata['x86_64'][0]['CFBundleExecutable']:
        raise ValueError('Input apps have different executable names')
    for relative, pattern in [('backend', '*.py'), ('tools/mkgmap', '*.jar')]:
        values = [inventory(app / 'Contents/Resources' / relative, pattern) for app in inputs.values()]
        if values[0] != values[1]:
            raise ValueError(f'Native app {relative} files differ; build both from the same revision and compiler inputs')
    output.mkdir(parents=True, exist_ok=True)
    final_app = output / APP_NAME
    with tempfile.TemporaryDirectory(prefix='reviver-assemble-') as name:
        temporary = Path(name)
        merged = temporary / APP_NAME
        command(['/usr/bin/ditto', inputs['arm64'], merged])
        intel_runtime = merged / 'Contents/Resources/runtimes/x86_64'
        if intel_runtime.exists():
            shutil.rmtree(intel_runtime)
        command(['/usr/bin/ditto', inputs['x86_64'] / 'Contents/Resources/runtimes/x86_64', intel_runtime])
        slices = []
        for architecture in ARCHITECTURES:
            path = temporary / ('main-' + architecture)
            extract_slice(metadata[architecture][1], architecture, metadata[architecture][2], path)
            slices.append(path)
        executable = merged / 'Contents/MacOS' / metadata['arm64'][0]['CFBundleExecutable']
        command(['/usr/bin/lipo', '-create', *slices, '-output', executable])
        executable.chmod(0o755)
        command(['/usr/bin/strip', '-S', '-x', executable])
        resources = merged / 'Contents/Resources'
        config = json.loads((resources / 'Runtime.json').read_text())
        config.update({'distribution': 'standalone', 'architectures': ARCHITECTURES})
        (resources / 'Runtime.json').write_text(json.dumps(config, indent=2) + '\n')
        # Package sources before sealing the app in case the source packager adds notices.
        sources_ready, blockers = source_package(merged, output, version)
        identity = os.environ.get('REVIVER_SIGN_IDENTITY', '').strip() or '-'
        command(['/usr/bin/xattr', '-cr', merged])
        command([sys.executable, PROJECT / 'scripts/sign-release.py', '--app', merged, '--identity', identity])
        notarized = notarize(merged, temporary, identity)
        # Move the signed app before validation to exercise relocation once more.
        command(['/usr/bin/ditto', merged, final_app])
        checks = validate_architectures(final_app, output)
        valid = all(checks.values())
        unsigned_allowed = os.environ.get('REVIVER_ALLOW_UNSIGNED') == '1'
        signed = identity != '-'
        distributable = valid and sources_ready and (notarized or unsigned_allowed)
        if not valid:
            blockers.append('One or more architecture validation checks failed.')
        if not notarized and not unsigned_allowed:
            blockers.append('Not notarized; unsigned public distribution was not explicitly enabled.')
        stem = f'Legacy-GPS-Reviver-{version}-universal'
        archive = output / (stem + '.zip')
        command(['/usr/bin/ditto', '-c', '-k', '--sequesterRsrc', '--keepParent', final_app, archive])
        disk_stage = temporary / 'disk-image'
        disk_stage.mkdir()
        command(['/usr/bin/ditto', final_app, disk_stage / APP_NAME])
        (disk_stage / 'Applications').symlink_to('/Applications', target_is_directory=True)
        (disk_stage / 'INSTALL.txt').write_text(install_notes(notarized, signed))
        (output / 'INSTALL.txt').write_text(install_notes(notarized, signed))
        image = output / (stem + '.dmg')
        command(['/usr/bin/hdiutil', 'create', '-volname', 'Legacy GPS Reviver', '-srcfolder', disk_stage,
                 '-format', 'UDZO', image])
        artifacts = [archive, image]
        source_archive = output / 'Sources.tar.gz'
        if source_archive.is_file():
            artifacts.append(source_archive)
        manifest = {'version': version, 'architectures': ARCHITECTURES,
                    'validation': {'valid': valid, 'architectures': checks},
                    'distribution': {'signed': signed, 'notarized': notarized,
                                     'unsignedAllowed': unsigned_allowed, 'sourcesReady': sources_ready},
                    'distributable': distributable, 'blockReasons': blockers,
                    'artifacts': [{'name': path.name, 'bytes': path.stat().st_size, 'sha256': digest(path)}
                                  for path in artifacts]}
        manifest_path = output / 'release-manifest.json'
        manifest_path.write_text(json.dumps(manifest, indent=2) + '\n')
        # The manifest does not hash this file, avoiding a circular digest.
        (output / 'SHA256SUMS.txt').write_text(''.join(f'{digest(path)}  {path.name}\n' for path in [*artifacts, manifest_path]))
        print(json.dumps({'valid': valid, 'distributable': distributable, 'blockReasons': blockers}))
        return valid


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--arm64', type=Path, required=True)
    parser.add_argument('--x86_64', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--version', required=True)
    args = parser.parse_args()
    if not re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+(?:-[A-Za-z0-9.-]+)?', args.version):
        parser.error('Use a semantic version such as 0.1.0 or 0.1.0-beta.1')
    try:
        valid = assemble(args.arm64, args.x86_64, args.output, args.version)
    except (OSError, ValueError, RuntimeError, subprocess.CalledProcessError) as error:
        print(f'Release assembly failed: {error}', file=sys.stderr)
        return 1
    return 0 if valid else 1


if __name__ == '__main__':
    raise SystemExit(main())
