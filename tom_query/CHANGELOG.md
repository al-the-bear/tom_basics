# Changelog

## 0.2.0

### Added

- **The `match:` grammar** (`MatchGrammar`, `MatchCondition`): a query
  language over item properties, as boards, smart lists and indexes write it
  in YAML. A grammar lists its facets — `MatchValueFacet` (one value or a
  list, optionally hierarchical, with a value check the caller supplies) and
  `MatchDateFacet` (the keywords `overdue`, `today`, `this-week`,
  `this-month`, `none` as `MatchDateKeyword`, or a `{from, to}` window as
  `MatchDateValue`; `overdueAlso` says what an overdue item must also be).
  `parse` refuses an unknown facet, a value the facet's check refuses and a
  nested value (the grammar has no boolean operators); `toMap` re-encodes in
  the grammar's order with a single value as a scalar, so a load and a save
  write the same bytes; `lower` gives the `TomPropertyQuery`, relative dates
  resolved against the day passed in; `hasItemFacets` tells whether a facet
  marked `item` is named. `encodeMatchDate` / `decodeMatchDate` write and read
  a `yyyy-MM-dd` day.
- **Sort keys** (`MatchSortKey`): a named key whose direction and case rule
  are the key's own, parsed by name among a caller's keys, with `sorter`
  giving the `TomPropertySorter` in that direction.

## 0.1.0

### Package

- Lives in the basics repository (`tom_ai/basics/tom_query`); it was
  `tom_core_query` in `tom_ai/core` before its first release.

### Added

- **Conditions.** `TomPropertyQuery`, a conjunction of `TomQueryTerm`s over a
  `TomPropertyLookup`; the predicates `TomAnyOf` (with segment-aware
  hierarchical matching through `tomCoversPath`), `TomDateWindow` and
  `TomUnset`; `TomPropertyPredicate` for an application's own.
- **Sorting.** `TomPropertySorter`, unset last in both directions and ties
  broken ascending.
- **The index contract.** `TomIndex`, `TomIndexEntry`, and `TomIndexQuery`,
  the one implementation of `query`.
- **Backlinks.** `TomBacklinkIndex` over a `TomRefSource`, with `TomRefSlot`
  and `TomBackref`.
