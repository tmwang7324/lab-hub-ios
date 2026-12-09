# Block buttons write the plan at once; a note can replan the day

Each tap on a block button becomes a block event that the phone queues and sends to a vault workflow, which sets that block's status and actual end in the plan right away and commits. A Failed tap with a what-happened note also replans the blocks that haven't started, using a cheap model that returns plan JSON for `write_plan.py --replace` to validate, and commits straight to `main` (undo is a revert). The lock screen and feed need the new status now, and a plan that's wrong for the rest of the day is worth fixing within minutes, not at night.

## Considered Options

- **Log taps, consolidate into the plan at the end of the day:** the plan and feed stay wrong all evening, and a forgotten call can't move the rest of the day.
- **Preview a replan on the phone before it commits:** safer, but another round trip on the lock screen. The app instead shows the plan changes after the fact, with undo.

## Consequences

- A block is matched by the task text the tap saw first, then by row, because a replan shifts row-based block ids. An event that matches neither is rejected.
- Each commit carries `Event-Id: <uuid>`; the workflow skips an event already in the git log, so a retried send never applies twice. Runs are serialized with a GitHub concurrency group.
- The feed gains a per-plan list of plan changes, copied from the plan's `## Changes` section; the app never computes them.
- Which model runs the replan is still open; only "plan JSON in, validated plan JSON out" is fixed.
