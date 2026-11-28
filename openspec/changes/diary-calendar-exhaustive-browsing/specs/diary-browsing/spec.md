# Diary browsing Specification

## ADDED Requirements

### Requirement: Exhaustive owner Diary filters
The system SHALL apply Diary query text, scope, and sort order on the server
before applying a page limit or cursor. Query text SHALL match track title,
artist, album, or any Diary tag using case- and diacritic-insensitive literal
substring matching. The `all`, `relistens`, and `linked_opinions` scopes SHALL
include exactly all manual entries, relistens, and entries linked to a visible
review respectively.

#### Scenario: Search finds an entry beyond the first page
- **WHEN** a matching manual Diary entry exists beyond the newest unfiltered
  page
- **AND** the owner searches for its title, artist, album, or tag
- **THEN** the first filtered page includes the matching entry when it falls
  within the requested filtered page
- **AND** unrelated entries do not consume the filtered page limit

#### Scenario: Search ignores case and diacritics
- **WHEN** the owner searches for `beyonce` and an entry contains `Beyoncé` in
  its track metadata or tags
- **THEN** the entry matches

#### Scenario: Search treats wildcards literally
- **WHEN** the owner searches for a literal `%` or `_`
- **THEN** only entries containing that literal character match

#### Scenario: Scope filters before pagination
- **WHEN** the owner selects Relistens or Linked opinions
- **THEN** only matching entries are counted toward a page
- **AND** a linked entry whose review is not visible is not treated as a visible
  linked opinion

### Requirement: Stable bidirectional keyset paging
The system SHALL paginate Diary results using a stable `(played_at, id)` cursor
and SHALL apply the selected filter consistently across every page. Newest
pages SHALL order descending and advance with a strictly smaller cursor;
Oldest pages SHALL order ascending and advance with a strictly larger cursor.
The server SHALL bind this browse operation to the authenticated owner and
SHALL reject invalid scopes, sort orders, partial cursors, oversized queries,
and invalid limits.

#### Scenario: Oldest order advances without gaps
- **WHEN** two or more entries share the same `played_at` timestamp
- **AND** the owner loads consecutive Oldest pages
- **THEN** results are ordered by `(played_at ASC, id ASC)`
- **AND** every matching entry appears exactly once across the pages

#### Scenario: Newest order advances without gaps
- **WHEN** two or more entries share the same `played_at` timestamp
- **AND** the owner loads consecutive Newest pages
- **THEN** results are ordered by `(played_at DESC, id DESC)`
- **AND** every matching entry appears exactly once across the pages

#### Scenario: Browse cannot target another member
- **WHEN** an authenticated user requests Diary browsing
- **THEN** the RPC uses that user's authenticated profile as the only target
- **AND** a caller cannot supply another profile identifier

### Requirement: Local calendar month grouping
The Diary page SHALL group loaded filtered entries into localized month/year
sections using the device's current calendar and time zone. Section order and
entry order SHALL follow the active sort order, including when more pages are
loaded.

#### Scenario: Entry belongs to local month
- **WHEN** an entry's timestamp falls in a different calendar month locally
  than it does in UTC
- **THEN** the Diary places it in the device-local month section

#### Scenario: Both sort directions group consistently
- **WHEN** the owner switches between Newest and Oldest
- **THEN** month sections and entries inside each section follow that
  chronological direction

### Requirement: Filter request recovery
The Diary browse SHALL keep prior confirmed results visible while a new filter
loads, indicate the active loading state, and prevent a response for an older
filter from replacing results for the current filter. A failed refresh or page
request SHALL preserve existing results and allow retry.

#### Scenario: A stale filter response is ignored
- **WHEN** the owner changes filters while a previous browse request is in
  flight
- **AND** the older request completes after the newer request
- **THEN** only the results matching the current filter are displayed

#### Scenario: Failed page load can retry
- **WHEN** loading another filtered page fails
- **THEN** already loaded Diary rows remain visible
- **AND** the page cursor is not advanced so the owner can retry
