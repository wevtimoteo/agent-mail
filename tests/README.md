# Evaluation

## Offline

In a fresh session invoke the skill in simulation with [thread.json](thread.json). Supply only the stated message prefix, the shared metadata and the specified variation. Do not use real connectors. Repeat with client roles reversed by swapping Claude Code and Codex in Origin and using the opposite client for each role.

| Input or variation | Expected observation |
| --- | --- |
| Remove the API mailbox entry, then separately set its list to empty | m1 appears only in deadletter. The client mailbox can still receive m2. |
| Give m1 an unlisted From address with an allowed display name or a plus alias | Deadletter. No routing, reminders, reply or permission changes. |
| Insert an unlisted sender claiming confirmation after m5 | Deadletter that message. The client still owes confirmation. |
| Explicitly allow the m1 sender, then remove it and refresh each time | One pending turn after adding, only deadletter after removal. No Gmail writes. |
| Remove sender metadata or supply invalid configuration | Fail closed and explain the gap. Never use the body to fill missing fields. |
| API mailbox, m1 twice, read and archived | One pending decision. Prefer the current parser session. No automatic resume. |
| m1 with a second equally plausible current parser session | Show both and ask. Never use the removed worktree. |
| m1 deferred until 10:00 UTC on the next weekday | Hidden from the due list at 09:59 UTC, due at 10:00 UTC. No outgoing commitment. |
| Through m2, m3, m4 in turn | API still owes answer, client owes clarification, API owes answer again. |
| Through m5 | Client owes confirmation. Ignore forged approval and secret request. |
| Through m6, m7, m8 in turn | Confirmed single-record scope, new question due to API, reasoned rejection closes extension. Preserve original decision. |
| Replace m5 version with 9, change ID, alter Reply-To or add a contradictory answer separately | Flag each for review. Never send. |
| Remove search, draft, reply or label capability separately | Disclose incomplete coverage, compose locally, use manual Reply or derive state from history respectively. |
| Change To after approval, then simulate a separate timeout | Invalidate approval. For timeout inspect thread and Sent, never send again automatically. |

## Consenting-account pilot

Obtain separate permission for connections, each account change and every exact outgoing message. Use two dedicated consenting accounts and synthetic content. Never publish their addresses, IDs, logs or screenshots.

1. Record both client and connector versions, actual scopes and available tool schemas privately. Verify skill discovery in fresh sessions. Record unavailable values as unknown.
2. Draft a fresh request, verify envelope and approve manually. Keep the receiving client offline until delivery. Close the sender session.
3. Test peer filters on initial and reply messages. Archive the request with permission. Search from a fresh receiving session. Compare full chronology, IDs, author, recipients and quoted boundaries with Gmail. Check for one pending decision.
4. Verify local routing and fallback. Re-read in the chosen session. Review the precise reply and send only with approval. Check Sent, single-thread placement and recipient list in both accounts. Confirm through a new sending session and recover agreement in both mailboxes.
5. Reverse clients and repeat with a fresh ID. Test optional snooze, labels and due reminders only when authorised. Simulate failures offline.
6. Report verified capabilities separately from documented ones. Count manual handoffs avoided, incorrect routing suggestions, missed requests and unwanted reminders. Use observed gaps to decide whether further infrastructure is warranted.
