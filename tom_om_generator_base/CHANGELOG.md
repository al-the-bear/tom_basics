# Changelog

## 0.1.0

- `createAnalysisDriver(packagePath)`: an analyzer driver for a model package with an embedded SDK summary; refuses a package with dependencies and no package config (`UnresolvedPackageException`).
- `ModelReader(driver, rules)`: reads the classes and enums of an annotated model into `ModelClass`, `ModelField`, `ModelEnum` and `AnnotationData`, with doc comments (a class's, a field's, an enum's and each enum constant's, `///` markers removed), constant-folded annotation arguments and the type classification of each field (list, nullable, enum, opaque, primitive, complex).
- `ModelRules`: the extension point for model-specific rules (source files, opaque types, serialized constant objects, argument overrides, class and field extras).
- `PackageTreeWriter`: writes a generated package tree in sorted order, skips unchanged files, and deletes only files its ledger of the previous run lists, never hand-written files beside the output.
- `formatDart` and `DartFormat`: formatting with the pinned `dart_style` 3.1.14 in each file's language version.
- `writeManifest` with `ManifestSpec` for `pubspec.yaml`, `pyproject.toml`, `package.json`, `Cargo.toml`, `pom.xml`, the Go version source and Makefiles; `readManifestVersion`, `rewriteManifestVersion`, `alignManifestVersionContent`.
- `ensureGitignoreContent`: the managed build-artifact globs of a generated package.
- The object-model vocabulary (`package:tom_om_generator_base/annotations.dart`): `@ObjectModel` with the format major, `@StoredIn`, `@WriteDiscipline`, `@Targets`, `@SchemaIdentity`, `@Open`, `@Field` (with the value keywords `minimum`, `maximum`, `minLength`, `maxLength`, `minItems`, `maxItems`, `itemMinLength`, `itemMaxLength`), `@RefersTo`, `@InverseOf`; `ObjectModelRules` reads it into `ConceptSpec` and `FieldSpec`, `validateObjectModel` checks a definition (a value keyword where it does not apply, a minimum above its maximum included).
- `JsonSchemaWriter` and `SchemaHooks`: JSON Schema (draft 2020-12) from the read model — `$id`, descriptions (of classes, fields and enums), required lists, enums, patterns, defaults, value bounds, lengths and element counts, `additionalProperties` from openness, optional fields admitting null — deterministic, with hooks for model-specific keywords.
