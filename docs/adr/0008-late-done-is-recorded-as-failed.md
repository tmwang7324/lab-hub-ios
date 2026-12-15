# A late Done is recorded as failed

The block buttons are Done and Skip. Failed is no longer a button: guessing on the lock screen, minutes before the end, whether a block will fail was not realistic. A block is now failed when Done is tapped after its end minute (a 9:00 end: 9:00:59 is on time, 9:01 is late). The vault's `log_block.py` makes that call from the tap time, not the phone, so there is one rule and an event queued offline is judged by when it was tapped, not when it arrived. An unfinished block is skipped or left for the missed rule; it is never failed. The what-happened note moves from Failed to Skip.

## Considered Options

- **The phone decides and sends `failed`:** two copies of the rule, and a queued tap could be judged by the wrong clock. The phone only predicts the result for its "Marked done (late)" label, through the same minute rule.
- **Keep a Failed button:** it asks for a prediction before the end, which is what this replaces.

## Consequences

- Supersedes the note-on-Failed part of ADR 0005; the rest of 0005 stands.
- `failed` now means finished late. In the vault's `blocks.json` a failed row marks the block `done`, with the attempt recorded as `failed`. The vault CLAUDE.md hard-stop rule and `/daily-plan` stop telling you to mark an unfinished block failed.
- The vault still accepts `failed` taps queued by an older build, so none are lost.
