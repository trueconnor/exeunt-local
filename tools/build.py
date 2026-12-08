#!/usr/bin/env python3
"""Build an ad-hoc signed app using only Apple Command Line Tools; no downloads."""
from pathlib import Path
import argparse, hashlib, json, platform, plistlib, shutil, subprocess, sys

ROOT = Path(__file__).resolve().parents[1]

def run(*args):
    subprocess.run([str(a) for a in args], check=True)

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--arch', choices=['native', 'arm64', 'x86_64', 'universal'], default='native')
    args = parser.parse_args()
    if platform.system() != 'Darwin':
        parser.error('Build on macOS with Xcode Command Line Tools installed.')
    run('/usr/bin/xcrun', '--find', 'swiftc')
    build = ROOT / 'build'
    build.mkdir(exist_ok=True)
    # tempfile avoids clobbering an older successful build on compiler failure.
    import tempfile
    with tempfile.TemporaryDirectory(prefix='exeunt-', dir=build) as tmp:
        tmp = Path(tmp)
        app = tmp / 'Exeunt.app'
        contents = app / 'Contents'
        macos = contents / 'MacOS'
        resources = contents / 'Resources'
        macos.mkdir(parents=True)
        resources.mkdir()
        native = 'arm64' if platform.machine() == 'arm64' else 'x86_64'
        archs = ['arm64', 'x86_64'] if args.arch == 'universal' else [native if args.arch == 'native' else args.arch]
        executables = []
        for arch in archs:
            binary = tmp / ('Exeunt-' + arch)
            run('/usr/bin/xcrun', 'swiftc', '-swift-version', '5', '-module-cache-path', build/'module-cache',
                '-target', arch+'-apple-macosx13.0', '-O', '-parse-as-library',
                *sorted((ROOT/'Exeunt').glob('*.swift')), '-o', binary)
            executables.append(binary)
        if len(executables) == 1:
            shutil.copy2(executables[0], macos/'Exeunt')
        else:
            run('/usr/bin/lipo', '-create', *executables, '-output', macos/'Exeunt')
        info = plistlib.loads((ROOT/'packaging/Info.plist').read_bytes())
        info['CFBundleShortVersionString'] = (ROOT/'VERSION').read_text().strip()
        (contents/'Info.plist').write_bytes(plistlib.dumps(info))
        (contents/'PkgInfo').write_bytes(b'APPL????')
        iconset = tmp/'AppIcon.iconset'
        iconset.mkdir()
        for icon in (ROOT/'Exeunt/Assets.xcassets/AppIcon.appiconset').glob('*.png'):
            shutil.copy2(icon, iconset/icon.name.replace('@1x', ''))
        run('/usr/bin/iconutil', '-c', 'icns', iconset, '-o', resources/'AppIcon.icns')
        # Translate the source string catalog without depending on Xcode's xcstringstool.
        catalog = json.loads((ROOT/'Exeunt/Localizable.xcstrings').read_text())
        localizations = {'en': {key:key for key in catalog['strings']}}
        for key, entry in catalog['strings'].items():
            for locale, value in entry.get('localizations', {}).items():
                unit = value.get('stringUnit')
                if unit and 'value' in unit:
                    localizations.setdefault(locale, {})[key] = unit['value']
                elif value:
                    raise ValueError('Unsupported string-catalog variation: '+key+' ('+locale+')')
        for locale, strings in localizations.items():
            folder = resources/(locale+'.lproj')
            folder.mkdir()
            # A .strings file can be a binary property list.
            (folder/'Localizable.strings').write_bytes(plistlib.dumps(strings, fmt=plistlib.FMT_BINARY))
        run('/usr/bin/codesign', '--force', '--sign', '-', '--options', 'runtime', app)
        run('/usr/bin/codesign', '--verify', '--deep', '--strict', app)
        product = build/'Exeunt.app'
        if product.exists(): shutil.rmtree(product)
        shutil.move(str(app), product)
        package = build/('Exeunt-'+info['CFBundleShortVersionString']+'-'+('-'.join(archs))+'.zip')
        if package.exists(): package.unlink()
        run('/usr/bin/ditto', '-c', '-k', '--sequesterRsrc', '--keepParent', product, package)
        run(sys.executable, ROOT/'tools/package-notices.py', package)
        manifest = {'version':info['CFBundleShortVersionString'], 'architectures':archs,
                    'signature':'ad-hoc; not Apple notarized', 'minimum_macos':'13.0',
                    'compiler':subprocess.check_output(['/usr/bin/xcrun','swiftc','--version'], text=True).strip(),
                    'zip':package.name, 'zip_sha256':hashlib.sha256(package.read_bytes()).hexdigest(),
                    'executable_sha256':hashlib.sha256((product/'Contents/MacOS/Exeunt').read_bytes()).hexdigest()}
        (build/'build-manifest.json').write_text(json.dumps(manifest, indent=2)+'\n')
        print(json.dumps(manifest, indent=2))

if __name__ == '__main__':
    main()
