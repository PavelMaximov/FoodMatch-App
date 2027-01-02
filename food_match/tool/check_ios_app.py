"""Check the actual compiled app before signing or distributing a build."""

import plistlib
import re
import sys
from pathlib import Path


def check_app(app, build_number):
    with (app / 'Info.plist').open('rb') as stream:
        info = plistlib.load(stream)
    pubspec = (Path(__file__).resolve().parents[1] / 'pubspec.yaml').read_text()
    version = re.search(r'^version: (\d+\.\d+\.\d+)\+', pubspec, re.M)[1]
    expected = {
        'CFBundleIdentifier': 'net.foodmatch.app',
        'CFBundleShortVersionString': version,
        'CFBundleVersion': build_number,
        'MinimumOSVersion': '15.0',
        'UILaunchStoryboardName': 'LaunchScreen',
        'FlutterDeepLinkingEnabled': False,
    }
    for key, value in expected.items():
        if info.get(key) != value:
            raise ValueError(f'{key} should be {value}, got {info.get(key)}')
    if not any('foodmatch' in entry.get('CFBundleURLSchemes', [])
               for entry in info.get('CFBundleURLTypes', [])):
        raise ValueError('Missing foodmatch URL scheme')
    for locale in ('en', 'de'):
        strings = app / f'{locale}.lproj' / 'InfoPlist.strings'
        if not strings.is_file():
            raise ValueError(f'Missing {locale} permission strings')
    for key in ('NSPhotoLibraryUsageDescription', 'NSCameraUsageDescription'):
        if not info.get(key):
            raise ValueError(f'Missing {key}')
    if 'NSLocalNetworkUsageDescription' in info:
        raise ValueError('Unexpected debug network permission')
    if not (app / 'Assets.car').is_file():
        raise ValueError('Missing compiled asset catalog')
    print(f"Verified {expected['CFBundleIdentifier']} {version} ({build_number}), iOS 15.0+")


if __name__ == '__main__':
    check_app(Path(sys.argv[1]), sys.argv[2])
