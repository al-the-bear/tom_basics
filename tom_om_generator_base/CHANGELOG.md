# Changelog

## 0.1.0

- `createAnalysisDriver(packagePath)`: an analyzer driver for a model package with an embedded SDK summary; refuses a package with dependencies and no package config (`UnresolvedPackageException`).
- `ModelReader(driver, rules)`: reads the classes and enums of an annotated model into `ModelClass`, `ModelField`, `ModelEnum` and `AnnotationData`, with constant-folded annotation arguments and the type classification of each field (list, nullable, enum, opaque, primitive, complex).
- `ModelRules`: the extension point for model-specific rules (source files, opaque types, serialized constant objects, argument overrides, class and field extras).
