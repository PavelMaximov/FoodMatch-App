# FoodMatch mobile app

Use Flutter 3.41.7 or a compatible stable SDK. Start the [API](../backend/README.md) and follow [Device configuration](../docs/dev-run.md). The Supabase project must match the one configured on the API. Only the project URL, public client key and API origin belong in the mobile configuration.

```sh
flutter pub get
python3 tool/generate_ui_catalog.py --check
flutter analyze
flutter test
```

After editing both UI language files, regenerate the catalogue with `python3 tool/generate_ui_catalog.py`. Preserve the compatibility readers in the dish models when updating serialization. See the [release guide](../docs/release-guide.ru.md) for signing, build settings and site links.
