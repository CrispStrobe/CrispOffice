# Contributing

## Workspace

Use the Flutter version in [`.fvmrc`](.fvmrc) and its bundled Dart SDK. The
root [pubspec](pubspec.yaml) lists workspace packages. Studio lives in the
editor's `example` directory. Run these commands from the repository root.

```bash
flutter pub get --enforce-lockfile
(cd packages/quds_office_engine && dart test)
(cd packages/quds_office_editor && flutter test --no-pub)
(cd packages/quds_office_editor/example && flutter test --no-pub test)
python3 -m unittest discover -s tool/ci -p 'test_*.py'
bash tool/ci/test_packages.sh
```

[Release qualification](docs/release-qualification.md) covers browser recovery,
fidelity, provider fixtures and performance checks.

## Rules

- Complete work. No `TODO` stubs or placeholder returns.
- 100% type safety: no `dynamic`, no untyped maps.
- Engine package: no Flutter, no `dart:ui`.
- Editor canvases: `RenderBox` / `LeafRenderObjectWidget` only. Do not use
  `TextField`, `TextFormField`, `EditableText`, `SelectableRegion`,
  `ListView`, `SingleChildScrollView`, or `InteractiveViewer` on the
  document surface. Host chrome (the studio example) may use Material.
- Prefer `Uint8List` views, index slicing, and pooling over heap-heavy trees.

## Pull requests

1. Keep engine and editor changes separable when you can.
2. Add or update tests next to the behavior you change.
3. Update the package `CHANGELOG.md` if the public API or user-visible
   behavior changes.
4. Do not bump versions unless we are cutting a release.

## Publishing

Maintainers: see [docs/PUBLISHING.md](docs/PUBLISHING.md).
Each package is published **separately** on pub.dev.
