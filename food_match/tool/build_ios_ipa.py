"""Build a signed FoodMatch IPA on macOS from public client settings only."""

import argparse
import base64
import json
import os
import re
import subprocess
import tempfile
from pathlib import Path

from check_ios_app import check_app

API_HOST = 'api.food-match.net'
ROOT = Path(__file__).resolve().parents[1]


def public_key(key, project):
    if re.fullmatch(r'sb_publishable_[A-Za-z0-9_-]{20,}', key):
        return True
    # Reject privileged legacy keys and mismatched projects before bundling.
    # This is an input check, not JWT authentication.
    try:
        _, payload, _ = key.split('.')
        claims = json.loads(base64.urlsafe_b64decode(payload + '=' * (-len(payload) % 4)))
        return (isinstance(claims, dict) and claims.get('role') == 'anon'
                and claims.get('ref') == project)
    except (ValueError, UnicodeError):
        return False


def client_settings(source):
    api = 'https://' + API_HOST
    if source.get('API_BASE_URL', api) != api or source.get('PRODUCTION_API_HOST', API_HOST) != API_HOST:
        raise ValueError('Expected the production FoodMatch HTTPS origin')
    url = source.get('SUPABASE_URL', '')
    match = re.fullmatch(r'https://([a-z0-9]{20})\.supabase\.co/?', url)
    if not match:
        raise ValueError('Set SUPABASE_URL to the hosted project HTTPS origin')
    key = source.get('SUPABASE_ANON_KEY', '')
    if not public_key(key, match[1]):
        raise ValueError('Use a publishable key or the matching project anon key')
    pages = str(source.get('PUBLIC_PAGES_ENABLED', 'false')).lower()
    if pages not in ('true', 'false'):
        raise ValueError('PUBLIC_PAGES_ENABLED must be true or false')
    return {
        'SUPABASE_URL': url.rstrip('/'),
        'SUPABASE_ANON_KEY': key,
        'API_BASE_URL': api,
        'PRODUCTION_API_HOST': API_HOST,
        'PUBLIC_PAGES_ENABLED': pages,
        'REQUIRE_HTTPS_IN_RELEASE': 'true',
        'ALLOW_INSECURE_HTTP_FOR_DEV': 'false',
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--config', type=Path, help='Local JSON instead of environment variables')
    parser.add_argument('--build-number', required=True)
    parser.add_argument('--export-options-plist', type=Path)
    parser.add_argument('--check-only', action='store_true')
    args = parser.parse_args()
    if not re.fullmatch(r'[1-9][0-9]*', args.build_number):
        parser.error('Use a positive integer build number')
    try:
        source = json.loads(args.config.read_text()) if args.config else os.environ
        settings = client_settings(source)
    except (ValueError, TypeError, AttributeError, OSError) as exc:
        parser.error(str(exc) if type(exc) is ValueError else 'Check the client settings file')
    if args.check_only:
        print('Client settings passed local validation')
        return
    with tempfile.TemporaryDirectory() as temp:
        config = Path(temp) / 'client.json'
        config.write_text(json.dumps(settings))
        command = ['flutter', 'build', 'ipa', '--release',
                   f'--build-number={args.build_number}', f'--dart-define-from-file={config}']
        if args.export_options_plist:
            command.append(f'--export-options-plist={args.export_options_plist.resolve()}')
        else:
            command.append('--export-method=app-store')
        output = ROOT / 'build/ios/ipa'
        before = {p: p.stat().st_mtime_ns for p in output.glob('*.ipa')}
        subprocess.run(command, cwd=ROOT, check=True)
        fresh = [p for p in output.glob('*.ipa') if before.get(p) != p.stat().st_mtime_ns]
        if len(fresh) != 1:
            raise SystemExit('Expected one new signed IPA. Check signing and export logs.')
        subprocess.run(["ditto", "-x", "-k", str(fresh[0]), temp], check=True)
        app, = (Path(temp) / 'Payload').glob('*.app')
        check_app(app, args.build_number)
        subprocess.run(['codesign', '--verify', '--strict', str(app)], check=True)
        print(f'Validated {fresh[0].name}')


if __name__ == '__main__':
    main()
