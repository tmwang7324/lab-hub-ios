# Block buttons write the plan at once

Each tap on a block button becomes a block event that the phone queues and sends to a vault workflow, which sets that block's status and actual end in the plan right away and commits. A what-happened note from a Failed tap is saved word for word in that day's journal; it does not change the plan. The lock screen and feed need the new status now, not after a nightly consolidation.

## Considered Options

- **Log taps, consolidate into the plan at the end of the day:** the plan and feed stay wrong all evening.
- **Let the note replan the rest of the day with a model:** deferred (2026-12-09). Notes are only logged for now; a replan can be added later on top of the same event.

## Consequences

- A block is matched by the task text the tap saw first, then by row, because block ids are row numbers. An event that matches neither is rejected.
- Each commit carries `Event-Id: <uuid>`; the workflow skips an event already in the git log, so a retried send never applies twice. Runs are serialized with a GitHub concurrency group.
