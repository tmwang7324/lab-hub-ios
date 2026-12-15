# Done after Skip

A skipped work block keeps one button, Done, for a block you skipped and then finished anyway. Done opens the what-happened form, and Submit sends a Done event with the note. The vault's `log_block.py` already accepts a second event on a row and applies the late rule from ADR 0008, so a Done after the block's end is recorded as failed, with the tap time as Actual end. Done and failed blocks stay final.

## Considered Options

- **Keep skipped final:** a wrong Skip then needs a hand edit in the vault, which is what happened on 2026-12-15.
- **Let the new note replace the Skip note:** the journal is the person's file and `log_block.py` only appends to it. The Done note goes under its own heading below the Skip note, and both stay as the record.
- **Done without the form:** the Skip note in the journal would then read as the last word on the block.

## Consequences

- Only the app's timeline offers it. The Live Activity of a skipped block is already dismissed.
- If the Skip is still waiting in the phone's queue, the Done is not queued (first tap wins) and the app says to try again once the block shows as skipped.
