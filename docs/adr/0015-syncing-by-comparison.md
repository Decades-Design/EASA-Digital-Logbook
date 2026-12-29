# ADR-0015: Sync end-to-end encrypted records, found by comparison

**Status:** Accepted
**Date:** 2026-12-30

## Context

Pilots want one logbook on several devices, and a way back after losing a phone. ADR-0005 allows
syncing as an optional layer. The owner's condition is that nobody but the pilot can read the data,
the owner included.

## Decision

- The server stores encrypted records and one sequence number per pilot. It cannot merge anything, so
  the devices do. An upload is refused if the device hasn't seen everything before it.
- A device finds its own changes by comparing the logbook with a copy of each record as last synced
  (`sync_base`), instead of tracking edits. No repository has to know about syncing.
- Where the same flight or simulator session changed on two devices, the pilot is always asked, and so
  for every other record except own goals, saved import settings and the order of licences, where the
  newest change wins. Until they answer, each device keeps its version.
- An export stands. Another version of an exported entry only ever becomes a correction after it, and
  the version not chosen stays in the revision history, which is synced (amends ADR-0003).
- Joining two logbooks and restoring a backup are explicit choices, never guessed.

Hosting is to be PocketBase at PikaPods in the EU. Only the merging is built so far, in
`lib/data/sync/`, tested against a server in memory. Nothing in the app uses it.

## Alternatives considered

Change tracking with triggers or timestamps: every write path would have to take part, and one that
didn't would lose data silently. Merging field by field: two half-edits can add up to a flight nobody
flew. A server that merges: it would have to read the data.

## Consequences

Each synced record is stored twice on the device, and each sync reads the whole logbook. A new table
needs a rule in `sync_kinds.dart`, and a test fails without one. What a newer app adds is kept and
sent back by an older one, except inside JSON columns, for which `syncFormat` has to be raised.
