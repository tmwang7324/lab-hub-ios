# Review: persistent dismissals (PR 45, vault PR 9), Claude pair + Codex adversarial + council

## Where things stand
- Built by Codex: tickets #39, #40, #42 and contract fix #46 (PR 45, base cfe1717 = Claude's #39 tests), #41 in vault PR 9 (204cb30).
- Mac at ece4a1d (after two Mac fixes, below): 504/504 Swift tests, unsigned build succeeds; vault 156/156.
- Council fixes pushed at 7fb5746 (C3-C6); Mac re-run pending.
- Waiting on Thomas: merge order 43 -> 44 -> 45, vault PR 9; on-phone #23 test 4 (swipe detection).

## Reports
- Claude Standards (S1-S10) and Claude Spec (P1-P8): verbatim in the thread's working files (/tmp/rev/claude-reports.md), summarised in the council table.
- Codex adversarial: layer 2 X1-X3, layer 3 X4-X5 (PR 45 comment 7571036255).

## Council (locations at 051de63)
| ID | Sources | Verdict | Location | Status |
|---|---|---|---|---|
| C1 | Mac compile | fix | LabHubCore/Sources/LabHubCore/AppGroupDismissalStore.swift:94,97 | fixed on Mac, ece4a1d (O_EXLOCK) |
| C2 | Mac test | fix | LabHubCore/Tests/LabHubCoreTests/EventQueueDismissalTests.swift:43,53 | fixed on Mac, ece4a1d (URLError) |
| C3 | P1 | fix | missing test; behaviour App/LiveActivity/WhatHappenedView.swift:29-31,49-52 | fixed 7fb5746 (DismissalCouncilFixTests.swift) |
| C4 | S1 | fix | AppGroupDismissalStore.swift:70-85; LiveActivityPlan.swift:312-322,440-447 | fixed 7fb5746 (corrupt file moved aside; Codex's "preserved" test changed to assert the bytes in .corrupt.json) |
| C5 | S2 | fix | EventQueue.swift:380-394,404-409,433-440; App/LiveActivity/ActivityKitController.swift:73-80 | fixed 7fb5746 |
| C6 | S4 | fix | ActivityKitController.swift:212-219 | fixed 7fb5746 |
| C7-C11 | X1-X5 | reject (already fixed by Codex) | see council | verified at HEAD |
| C12 | P2 | reject | BlockDismissal.swift:39-50 | spec #46 asks to abstain |
| C13 | S3, P3 | leave | stores only grow | follow-up ticket |
| C14 | P4 | leave | Shared/EventQueueHost.swift:58-73 | rare; tracker stays visible |
| C15 | P5 | leave | device-unverified machinery | note in PR body |
| C16-C22 | S5-S10, P6-P8 | leave | refactors / nits | no hidden bug |

## Other issues found in the run
- PR 45 did not compile as pushed (C1) and had one wrong test (C2): Codex had no Swift toolchain.
- Codex built layers 2 and 3 in one PR, beyond the layer-by-layer plan; its own reviews used general-purpose Codex agents.
- Claude's earlier #39/#41 implementation on claude/project-thread-6es3ku (both repos) is superseded and unmerged.
