import base64
import json
import plistlib
import tempfile
import unittest
from pathlib import Path

from build_ios_ipa import ROOT, client_settings
from check_ios_app import check_app

PROJECT = 'a' * 20


def legacy_key(role='anon', ref=PROJECT):
    payload = json.dumps(dict(role=role, ref=ref)).encode()
    return 'test.' + base64.urlsafe_b64encode(payload).decode().rstrip('=') + '.test'


class ReleaseSettingsTest(unittest.TestCase):
    def setUp(self):
        self.settings = dict(SUPABASE_URL=f'https://{PROJECT}.supabase.co',
                             SUPABASE_ANON_KEY=legacy_key())

    def test_only_public_settings_are_forwarded(self):
        result = client_settings(dict(self.settings, SUPABASE_DB_URL='unused',
                                      SUPABASE_SERVICE_ROLE_KEY='unused'))
        self.assertNotIn('unused', result.values())
        self.assertEqual(result['API_BASE_URL'], 'https://api.food-match.net')
        self.assertEqual(result['PUBLIC_PAGES_ENABLED'], 'false')
        key = 'sb_publishable_' + 'p' * 30
        result = client_settings(dict(self.settings, SUPABASE_ANON_KEY=key))
        self.assertEqual(result['SUPABASE_ANON_KEY'], key)

    def test_rejects_non_client_keys(self):
        for key in ('', 'invalid', 'sb_secret_' + 'x' * 30, legacy_key('service_role'),
                    legacy_key(ref='other')):
            with self.assertRaises(ValueError):
                client_settings(dict(self.settings, SUPABASE_ANON_KEY=key))

    def test_rejects_wrong_server(self):
        for field in ('API_BASE_URL', 'PRODUCTION_API_HOST', 'SUPABASE_URL'):
            with self.assertRaises(ValueError):
                client_settings({**self.settings, field: 'http://localhost:4000'})

    def test_release_identity_and_routes(self):
        with tempfile.TemporaryDirectory() as folder:
            app = Path(folder)
            info = plistlib.loads((ROOT / 'ios/Runner/Info.plist').read_bytes())
            info.update(CFBundleIdentifier='net.foodmatch.app', CFBundleVersion='22',
                        CFBundleShortVersionString='1.0.0', MinimumOSVersion='15.0')
            for lang in ('de', 'en'):
                path = Path(lang + '.lproj/InfoPlist.strings')
                (app / path).parent.mkdir()
                (app / path).write_bytes((ROOT / 'ios/Runner' / path).read_bytes())
            (app / 'Assets.car').touch()
            (app / 'Info.plist').write_bytes(plistlib.dumps(info))
            check_app(app, '22')
            with self.assertRaises(ValueError):
                check_app(app, '23')
            info.pop('CFBundleURLTypes')
            (app / 'Info.plist').write_bytes(plistlib.dumps(info))
            with self.assertRaises(ValueError):
                check_app(app, '22')
