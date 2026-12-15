# Coding standards

The Standards axis of `code-review` reads this file. Rules are in the owner's words where he gave them.

## Auto-fix rules (added 2026-12-15)

A finding in any of these three categories is fixed automatically, even if only one reviewer raised it. Don't pause to ask. Record it in the review log as `fixed (auto, standards)`. The usual limits still apply: change only the layer's owned files, never a `Tests` path, and the full suite must pass afterwards. A fix that breaks those limits goes to the owner.

1. **Concurrency issues.** Data races, actor reentrancy across an `await`, shared mutable state touched off its actor or queue, unguarded check-then-act, and tasks that outlive their owner. Fix with the existing pattern (an actor, `@MainActor`, a guard flag like `EventQueue.draining`) rather than a new mechanism.
2. **Duplicate lines that an abstraction call solves.** The same few lines repeated in two or more places, where one function, method or computed property could replace them. Fix by extracting it and calling it from every place. Don't extract a one-liner or a coincidental match.
3. **Duplicate log messages.** The same log text emitted from two places, or twice for one event. Fix by keeping one message at the place that knows the most and removing the other. Every log line must say something no other line says. Logs never contain task text, notes or the token.
