# Lab Hub iOS

An iPhone app and lock screen widget that show where you are in your daily plan. They read a feed that a GitHub Action builds from the vault.

## Language

**Feed**:
The `feed.json` file the Action builds. It covers whichever of yesterday's, today's and tomorrow's plans exist, and it is the only thing the app and widget read.
_Avoid_: data, JSON, schedule

**Stale feed**:
A feed whose `generated_at` is more than 26 hours old. Its blocks still show, each marked stale in the Moment so a surface can say it may be out of date, but it never claims nothing is left.
_Avoid_: old data, expired feed

**Feed-changed push**:
The one push the server sends when a new feed is built. It carries no plan data, only the signal to fetch again.
_Avoid_: sync push, update notification

**Plan**:
One day's planning note in the vault, as it appears in the feed: a date, priorities, and an ordered list of blocks. Its blocks never overlap in time; a plan where they do is a mistake in the vault, not something the app has to interpret.
_Avoid_: day, schedule

**Block**:
One row of a plan's table: a task with a start and end time. A block is either a work block or a break.
_Avoid_: event, slot, item

**Break**:
A block for rest or slack (lunch, dinner, buffer, close), not for work.
_Avoid_: gap, free time

**Private block**:
A block whose task is marked `[private]` in the plan. Anywhere that can be seen without unlocking the phone, it shows only as "Busy" and its end time.
_Avoid_: hidden block, secret block

**End reminder**:
The notification that buzzes you a few minutes before a work block ends.
_Avoid_: alert, alarm

**Missed block**:
A work block still marked planned an hour after it ended, because you never responded to its end reminder. It counts as not finished and is recorded with its own status, `missed`, which only the system sets.
_Avoid_: stale block, expired block, dropped block

**Moment**:
What the lock screen shows at a given instant: in a block, in a break, waiting for the next block, nothing left, or can't refresh. The three that show a block also say whether the feed is stale. Nothing left only comes from a fresh feed; a stale one gives can't refresh instead.
_Avoid_: state, status (status is a block's own outcome)

**Can't refresh**:
The Moment for when the phone has no usable feed: the feed is stale with no current or future block, or there is no feed at all (the first fetch failed and nothing is cached, or the fetched bytes can't be read). The app shows it with a one-line refresh problem saying why; the widget and Live Activity only send you to the app.
_Avoid_: error, offline

**Refresh problem**:
The one-line reason the app gives under can't refresh, such as the token being rejected or the feed being unreadable. It never contains the token or plan text. A missing or wrong Secrets value is not a refresh problem: it is a config problem, shown in the app's Config section.
_Avoid_: error message

**Cached feed**:
The last feed that was fetched and decoded successfully, kept in the shared App Group container so the app and widget can show a Moment without the network. A failed or unreadable fetch never replaces it.
_Avoid_: offline copy, backup

**Next block**:
The earliest block that hasn't started yet, across every plan in the feed. The plan it belongs to doesn't matter, so after a late block ends, the next block can be tomorrow's first one.
_Avoid_: upcoming task

**Nothing left**:
The moment when the feed has no current or future block. It replaces both "Done for today" and "No plan today".
_Avoid_: done for today, no plan today

### Writing back from the phone

**Block button**:
Done or Skip on a work block whose status is still planned or missed, tapped on the Live Activity or on any work block in the app's timeline (past, current or future); both behave the same. Skip also opens the what-happened note. A block that is done or failed shows its status instead, and that status is final. A skipped block still offers Done alone, for a block you finished after skipping it: it opens the what-happened note, and the vault records done, or failed when the tap is after the block's end (ADR 0009).
_Avoid_: action, tab, intent

**Block activity dismissal**:
The removal of the current block's Live Activity by a swipe or block button. Done dismisses it after the event is safely queued; Skip dismisses it after the note is submitted. Closing the note without submitting leaves the block unmarked and the activity visible. A swipe does not change the block’s outcome. A block button has the same dismissal effect whether tapped in the app or on the Live Activity. A dismissal remains in effect for that block across app and phone restarts; the next block can have its own Live Activity when it starts.
_Avoid_: completing the Live Activity

**Block event**:
One tap on a block button, recorded with its own id, the block as the tap saw it (id and task text), the status, the tap time and an optional what-happened note.
_Avoid_: log, tap log, message

**Late done**:
A Done tapped after the block's end minute (a 9:00 end: 9:00:59 is on time, 9:01 is late). The vault, not the phone, judges it by the tap time and records the block as failed, with the tap time as its actual end.
_Avoid_: overrun, failed tap

**Event queue**:
The phone's first-in-first-out list of block events not yet accepted by the vault. It sends one at a time and survives the app being closed.
_Avoid_: outbox, backlog

**What-happened note**:
Free text you write about a block after tapping Skip. Submitting it empty still marks the block skipped; closing it without submitting marks nothing. A non-empty note is saved word for word in that day's journal under the block's time and task; it never changes the plan.
_Avoid_: reflection (that is the end-of-block "How did it go?" flow), comment, log

### Deadlines

**Deadline**:
An unticked item in the vault's deadlines checklist: a due date, the item text and a priority (High, Med or Low). A ticked item is finished and is not a deadline any more. Deadlines are separate from plans and blocks: they have a date but no time, and nothing on the phone marks them done.
_Avoid_: due item, task, reminder

**Overdue deadline**:
A deadline whose due date is before the day the feed was built, in New York. It shows first, oldest first, in red. The feed decides this, not the phone, so between midnight and the morning build a deadline due yesterday is not overdue yet.
_Avoid_: late, missed (missed is a block status)

**Deadlines window**:
The day the feed was built through 14 days after it, in New York; the feed applies it, and the app shows the result as is. The app's deadlines section shows overdue deadlines, then those inside the window by date (High, then Med, then Low on the same date), then one line counting the deadlines after it. On a stale feed the section still shows, with one line saying it may be out of date; with no cached feed it is hidden.
_Avoid_: upcoming, horizon
