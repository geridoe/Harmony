# Spec Delta

## Purpose

Defines how readers react to and report a visible music review from its detail
screen while preserving review privacy, ownership, and existing feed summaries.

## ADDED Requirements

### Requirement: Review detail exposes independent reaction kinds
Review detail SHALL expose the Heart, Fire, Laugh, and Thinking reactions with a count and the authenticated viewer's selected state for each kind. Each reaction kind SHALL be independently toggleable, and selecting one kind SHALL NOT remove another.
Reaction counts SHALL remain exhaustive aggregates even when block policies hide the corresponding reaction rows; the response SHALL NOT expose the hidden actors or their reaction rows.

#### Scenario: Reader sees reaction state
- **WHEN** an authenticated reader opens a review they may view
- **THEN** detail shows each supported reaction's count and whether that reader has selected it

#### Scenario: Block-hidden reactions remain aggregate-only
- **WHEN** the reader can view a review but a block hides some reaction rows
- **THEN** the aggregate count includes those reactions without exposing their authors or rows

#### Scenario: Reader toggles one reaction
- **WHEN** a reader adds or removes one reaction kind
- **THEN** only that reader's state and that kind's count change, while other reaction kinds remain unchanged

#### Scenario: Reaction request fails
- **WHEN** a reaction mutation is rejected or cannot be confirmed
- **THEN** the detail retains the last confirmed reaction state and communicates that the action failed

### Requirement: Existing heart summaries remain heart-only
Review cards SHALL continue to show a heart-specific total, and reaction notifications SHALL continue to identify the review detail as their destination. Adding another reaction SHALL NOT be counted as a heart or alter the review's existing heart total.

#### Scenario: Non-heart reaction is added
- **WHEN** a reader adds Fire, Laugh, or Thinking to a review
- **THEN** the review's heart total remains unchanged and any resulting reaction notification still routes to that review

### Requirement: Readers can report another member's review from detail
Review detail SHALL offer the existing report flow for a visible review owned by another member and SHALL NOT offer reporting for the authenticated viewer's own review.

#### Scenario: Reader reports another member's review
- **WHEN** a reader chooses Report in another member's review detail
- **THEN** the standard report form accepts a reason and optional bounded details and submits the report for that review

#### Scenario: Report cannot be submitted
- **WHEN** report submission fails, including because the target is no longer reportable or an open report already exists
- **THEN** the form remains available, shows a recovery message, and does not claim the report was submitted

#### Scenario: Owner views own review
- **WHEN** the author opens their own review detail
- **THEN** owner edit/delete actions remain available and no report action is offered
