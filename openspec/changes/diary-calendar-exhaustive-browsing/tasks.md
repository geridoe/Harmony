# Tasks

## 1. Backend browse contract

- [x] 1.1 Add an additive owner-only RPC for full filters and cursor paging without changing legacy RPC contracts.
- [x] 1.2 Add database tests for owner binding, metadata/tag search parity, literal wildcards, scopes, validation, and both cursor directions.
- [x] 1.3 Document the new backend request contract and migration/deployment order.

## 2. Swift browse state

- [x] 2.1 Add the full-filter repository request and route Diary browse pages through the new RPC.
- [x] 2.2 Add isolated filtered browse state with stale-response protection, loading states, and retry-safe cursors.
- [x] 2.3 Test filter identity, stale response protection, and bidirectional cursor selection.

## 3. Diary calendar UI

- [x] 3.1 Render filtered results in localized device-local month/year sections preserving either sort order.
- [x] 3.2 Test deterministic month grouping, timezone boundaries, and both section orders.
- [x] 3.3 Verify controls reset paging, show exhaustive results, preserve rows on failures, and remain accessible.

## 4. Integration verification

- [x] 4.1 Run local Supabase/database, focused Swift/UI, full Simulator, OpenSpec, and diff checks; resolve regressions.
