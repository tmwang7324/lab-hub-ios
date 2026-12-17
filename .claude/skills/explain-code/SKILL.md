---
name: explain-code
description: Build a self-contained interactive HTML page that teaches a piece of code or a code change, with background, intuition diagrams, a top-down map of the types, how their state is mutated and the process flow, a guided walkthrough and a 5-question quiz. Use when Thomas asks to "explain this", "explain the diff/commit/PR", "teach me this file", "make an explainer", or right after Claude writes code in a language or framework he is still learning.
disable-model-invocation: false
---

# Explain Code

General copy of the lab-hub-ios project skill of the same name (that repo's `.claude/skills/explain-code/SKILL.md` keeps its Swift-specific version). Adapted from Geoffrey Litt's `explain-diff` skill (https://gist.github.com/geoffreylitt/a29df1b5f9865506e8952488eac3d524). Changes from the original: it also explains whole files or folders, not just diffs, and it teaches new languages by mapping them to ones the reader already knows.

## Input

One of:
- a commit, range, branch or PR → explain the **change** (`git diff`, `git show`)
- a file or folder → explain the **code as it is now**
- nothing → the last commit

Before exploring the code, read what the build already wrote down, so you start from a map instead of a search:
- `CODEBASE.md` at the repo root, if there is one: the module → path map, entry points and seams.
- The spec and the tickets the change implements, when the caller names them.
- The merged PRs in the range: find them with `gh pr list --state merged --search <sha>` (or `gh pr view`) for the commits in the range, and read each body and its review comments. A layer's tickets may share one PR, and a ticket committed straight to a branch has none; its commit messages stand in.

Then read the diff and the code around it. These documents tell you where to look and why the code is the way it is; the code is the only source for what it does. Check everything the page says about behaviour against the source, and copy every excerpt from the real file. Earlier explainer pages are not a source: they go stale.

## The reader

Thomas: a full-stack developer who knows **Python, TypeScript/React and Java**. Work out from the code which language, framework or platform here is new to him (for example Swift, SwiftUI and WidgetKit in an iOS repo, Rust, Go, a new framework). Map each new idea to the closest one he knows. Examples for Swift:
- `struct` value semantics vs. Java objects
- optionals (`?`, `if let`, `guard let`) vs. TypeScript `undefined` checks
- `async`/`await` and `Task` vs. JS promises
- `@State` / `@Observable` vs. React state
- protocols vs. Java interfaces
- `Codable` vs. `JSON.parse` plus a type

Say plainly when the new language has no close equivalent. If the code is in a language he already knows well, skip the mapping and focus on the design.

## Page structure

One long page with a table of contents at the top. No tabs.

1. **Background.** Skippable, beginner-friendly context: what this part of the project is for and where it sits. Then the narrower context for this code or change.
2. **Intuition.** The core idea before any code. Use a concrete example with toy data traced through the code. Include at least one diagram built in HTML/CSS (boxes and arrows, a timeline, a state flow). No ASCII art.
   When the code's behaviour depends on time or state, add an interactive **live demo** after the Intuition: a small in-page copy of the logic with a slider or Play button and toggles (for example today's behaviour versus planned tickets), a diagram that moves, and a log or value panel in the code's real format. Say it is an illustration, not the real code, and check its script runs before saving.
3. **Architecture map (top-down).** Explain the types before the line-by-line walkthrough, so the reader has a map when the code is spread across layers of abstraction (protocols, interfaces, structs, classes, generics, dependency injection). Work from the outside in:
   - **Type inventory.** Every type that matters here, grouped by role: protocols/interfaces, the concrete types that conform to them, and the data types they pass around (structs, classes, enums, records). For each type give one line on its job and its key fields, and say whether it is a value type (copied) or a reference type (shared), because that decides how a change spreads.
   - **Relationship diagram.** An HTML/CSS diagram of who conforms to or implements what, who owns or holds whom, and which concrete type actually sits behind each protocol or interface at runtime (where it is created or injected, with `file:line`). Readers lose the thread when a call goes through a protocol, so show where each one resolves.
   - **Hidden sources of values.** Defaults that don't appear at the call site: protocol-extension or interface default implementations, default parameter values, base-class fields, config or feature flags, environment and global/static state, and overrides that win over them. Say which one wins and why.
   - **State and mutation.** A table of the important state: where it is created, every place it is mutated (`file:line`), who reads it, and when (init, user action, network response, timer). Point out anything set once globally that changes behaviour everywhere.
   - **Process flow.** The end-to-end path from the entry point (app launch, request, user action, CLI command) to the output, as a numbered sequence or flow diagram naming the type and method at each step, including where data changes type (decode, map, wrap).
   - **Trace one value.** Pick the single value, flag or setting that best explains the behaviour and follow it from where it is defined, through every layer and protocol it passes, to where it takes effect, citing `file:line` at each hop. For example: where `isSwipeReportable` gets its default, where it is set to `false` for the whole app, and which view finally reads it.
   - **Structure diagrams.** Built in HTML/CSS, like every diagram on the page. Draw whichever of these the change makes most relevant, usually one or two, never all three by default. Choose by what the reader is most likely to get lost in: layered types → hierarchy; timing and lifecycle → state machine; work that crosses many modules → flow.
     - **Hierarchy:** protocols, the types that conform to them, enums, and who holds whom, as nested boxes or an indented tree, with a `file:line` link where each one resolves at runtime.
     - **Flow:** the path from the entry point to the output across modules, naming the type and method at each hop.
     - **State machine:** states as boxes and the events between them as labelled arrows (a timer, a tap, a refresh, a push), with what each transition writes.
   Keep it to the types the explained code touches; list others under "Not covered here".
4. **Code walkthrough.** The important parts in an order that builds understanding, not file order. For each part: a short excerpt, what it does, and a **language note** for any syntax that is new to him. Group trivial code (imports, boilerplate) into one line. Cite the source for every excerpt as `file:line` (or a range) and copy the excerpt from the real file, so the numbers can't drift; when the page lives in the repo, link each citation to the file.
5. **Quiz.** 5 multiple-choice questions of medium difficulty that test understanding, not recall. When the language is new to him, at least 2 should be about the language itself (for example "what happens if this optional is nil?"). Clicking an answer immediately shows right/wrong and a one-to-two-sentence explanation.

6. **Code review.** Only when the caller passes review reports (the `build-flow` workflow always does). Put the `## Standards` and `## Spec` reports on the page as received, one block each, with the one-line summary, and mark each finding **fixed** or **left**. Keep the axes separate and don't rerank. Redact any personal text, names or secrets a report quotes (replace with `[redacted: what it was]`), because the page may be published. If no reports were passed, omit this section.

## Format

- One self-contained `.html` file: inline CSS and JS, no external dependencies, readable on a phone.
- Code blocks are `<pre><code>` with `white-space: pre` (or `pre-wrap`) set. Check every block before saving.
- Use callouts for key concepts, definitions and edge cases.
- Save to `code explanation/YYYY-MM-DD-<short-slug>.html` at the root of the current repo (the folder name has a space; create it if missing). Do not publish it as an artifact, and never call the artifacts `watch` tool: a publish auto-arms a comment watch that hangs sessions. Don't commit the page unless asked; tell him the path.
- End by telling him the file path, plus one sentence on the most important idea to take away.

## Length

Prefer clarity over coverage. A single commit should come out to a page he can read in about 10 minutes. The architecture map can run longer when the code is heavily layered; that is where the reader most needs it. If the code is large, explain the main path and list the rest under "Not covered here".
