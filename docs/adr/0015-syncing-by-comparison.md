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
- One random key per pilot locks everything and never changes with the password. The server holds it
  locked with the password and with a recovery code, so either opens it, and neither can be worked out
  from what the server is sent to sign in. With both lost and no device signed in, the data is gone:
  that is what "nobody but the pilot" costs.
- The server sees how many records there are, their length to the nearest 256 bytes, when each
  changed and which belong together over time. It can't change, swap or replay a record unnoticed. It
  can hold back new ones, or show a device that is new, or told that the server was restored, an old
  copy: no device alone can tell.
- After a forgotten password, a code by email lets the pilot sign in, and one of these unlocks the
  logbook: the key saved in their Google or Apple account, a device still signed in, or the recovery
  code. We keep no spare key. The email alone can't change or erase a logbook: the server asks for
  proof that the device has the key. Without any of the three, the pilot can start a new online copy,
  and the old one is kept locked for 30 days.
- The phone saves the key in the Google or Apple account by itself, and the pilot can turn that off:
  in Google's Block Store, only on phones where it is end-to-end encrypted (Android 9 and a screen
  lock), and in the iCloud Keychain. Someone who gets into that account still needs a code from the
  pilot's email.

Hosting is to be PocketBase at PikaPods in the EU. The merging (`lib/data/sync/`), the encryption
(`lib/data/sync/crypto/`, with libsodium) and the server (`server/`) are built and tested together.
What signs in and syncs is in `lib/data/sync/online/`, the only code in the app allowed to go online. Its
screens are in `lib/ui/sync/`, hidden unless the app is built with the address of a server. None runs yet.

## Alternatives considered

Change tracking with triggers or timestamps: every write path would have to take part, and one that
didn't would lose data silently. Merging field by field: two half-edits can add up to a flight nobody
flew. A server that merges: it would have to read the data.

## Consequences

Each synced record is stored twice on the device, and each sync reads the whole logbook. A new table
needs a rule in `sync_kinds.dart`, and a test fails without one. What a newer app adds is kept and
sent back by an older one, except inside JSON columns, for which `syncFormat` has to be raised.
