# The standards' meta-schemas (test fixtures)

The official meta-schemas of OpenAPI 3.1, JSON Schema 2020-12 and AsyncAPI
3.0.0, as tom_specs_clitool vendors them in `tool/standards/` (copied from
there unchanged, without its Python validator): the parity tests validate
documents against them with `JsonSchemaValidator` and compare the findings
with Python's `jsonschema`.

| Folder | Standard | Version | Source | Retrieved |
| --- | --- | --- | --- | --- |
| `openapi-3.1/` | OpenAPI | 3.1 (schema 2022-10-07) | `https://spec.openapis.org/oas/3.1/schema/2022-10-07` (`schema-2022-10-07.json`), `…/oas/3.1/schema-base/2022-10-07` (`schema-base-2022-10-07.json`), `…/oas/3.1/dialect/base` (`dialect-base-2022-10-07.json`), `…/oas/3.1/meta/base` (`meta-base-2022-10-07.json`) | 2026-11-13 |
| `jsonschema-2020-12/` | JSON Schema | 2020-12 | `https://json-schema.org/draft/2020-12/schema` (`schema.json`) and its vocabularies `https://json-schema.org/draft/2020-12/meta/<name>` (`meta/<name>.json`: core, applicator, unevaluated, validation, meta-data, format-annotation, content) | 2026-11-13 |
| `asyncapi-3.0.0/` | AsyncAPI | 3.0.0 | `https://raw.githubusercontent.com/asyncapi/spec-json-schemas/master/schemas/3.0.0.json` (`asyncapi-3.0.0.json`, the bundled schema with every binding inlined) | 2026-11-13 |

Each file is identified by its own `$id`; the tests register every file here
under it (`JsonSchemaRegistry.addDirectory`), so no reference leaves this
folder.
