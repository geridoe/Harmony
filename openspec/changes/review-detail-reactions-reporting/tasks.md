# Tasks

## 1. Review engagement RPC

- [x] 1.1 Add a migration extending `get_review_engagement` with counts for every reaction kind and the viewer's selected kinds while preserving legacy fields, auth checks, visibility checks, and grants; add database tests for all kinds, independent viewer state, heart-count compatibility, and inaccessible reviews.
- [x] 1.2 Update the backend contract documentation with the new aggregate fields and verify the documented response matches the migration and database tests.

## 2. Swift reaction state

- [x] 2.1 Add a typed client representation for Heart, Fire, Laugh, and Thinking, decode the extended RPC response with safe defaults for legacy fixtures, and verify unit tests cover all values and missing optional fields.
- [x] 2.2 Generalize review reaction mutations to accept a kind, refresh confirmed aggregate state after success, preserve prior state and surface failure after errors, and verify unit tests cover independent toggles and failure recovery.
- [x] 2.3 Update review implementation documentation to describe independent reaction semantics and heart-only feed totals, then verify it agrees with the server contract.

## 3. Review detail actions

- [x] 3.1 Render four accessible reaction controls with per-kind counts and selected state, and verify a deterministic UI test can inspect all controls and toggle one without changing another.
- [x] 3.2 Add the existing report flow to non-owner review detail while preserving the owner's edit/delete menu, and verify UI tests cover non-owner reporting availability, report-form validation, and owner action gating.

## 4. Integration verification

- [x] 4.1 Run database tests, Swift unit tests, and the focused plus full simulator UI suites through XcodeBuildMCP; run strict OpenSpec validation and `git diff --check`, resolving any regressions before marking the change complete.
