# Client adapters

Use only tools actually exposed by the current client. Record the installed client, connector build if visible, grants and results before claiming compatibility. No live mailbox was tested for this release.

| Capability | Claude Code 2.1.345 | Codex CLI 0.178.0 |
| --- | --- | --- |
| Gmail connector version | Unknown, active connection unconfirmed | Unknown, plugin absent during inspection |
| Search and conversation access | Documented for Claude | Catalogue lists search_emails and read_email_thread |
| Drafts | Documented for Claude | create_draft and update_draft listed |
| Sending | Documented for Claude | send_email and send_draft listed |
| In-thread reply | Documented for Claude | Unknown |
| Label changes | Documented for Claude | apply_labels_to_emails listed |
| Archive inclusion, complete history, stable IDs, quoted boundaries, sender and recipient control, enforced confirmation | Untested | Untested |

## Claude Code

Invoke `/agent-mail inbox`. Inspect `/mcp` for the actual Gmail tools. [Claude Code connector discovery](https://code.claude.com/docs/en/mcp) and [Claude Workspace capabilities](https://support.claude.com/en/articles/10166901-use-google-workspace-connectors) describe different layers. Check each tool schema in the session.

## Codex

Invoke `$agent-mail inbox`. Inspect the available Gmail tool list. Catalogue names above describe possible mappings. Do not assume a listed plugin is installed or that send_email preserves a thread.

## Fallbacks

Live triage requires search and full conversation reads. If either is missing, ask for redacted thread text and state that inbox coverage is unknown. Without reliable IDs or full envelope fields, require manual verification. Use local drafts when draft tools are missing. Use manual Gmail Reply unless threading, approval and recipient control have all been verified. Derive state from conversations when labels are unavailable. Never send a probe.
