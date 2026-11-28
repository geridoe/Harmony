# Proposal

## Why

Diary search reaches the server, but Relistens / Linked opinions and Oldest
ordering are applied only to the pages already loaded in the client. A matching
entry outside those pages is therefore invisible, and ascending order cannot
be paged correctly. The long-term diary also lacks the year/month organization
called for by the product roadmap.

## What Changes

- Apply Diary text search, Relistens / Linked opinions scope, and Newest / Oldest
  ordering on the server before keyset pagination.
- Search track title, artist, album, and tags with the same case- and
  diacritic-insensitive behavior as the current client filter.
- Add stable ascending and descending keyset pagination for the owner-only
  manual Diary.
- Group returned entries by the user's local calendar month and year while
  preserving the selected order within and across sections.

## Capabilities

### New Capabilities
- `diary-browsing`: Exhaustive, owner-only Diary filtering, stable pagination,
  and local year/month grouping.

### Modified Capabilities

## Impact

The Diary view and store, its Supabase repository request, one additive
owner-bound RPC migration, database/client/UI tests, and implementation/design
documentation. Existing Diary creation, editing, audience, rating, and review
linkage contracts remain unchanged.
