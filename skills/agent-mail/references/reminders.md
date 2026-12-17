# Optional alerts and reminders

The skill runs on demand. No alerts or scheduled tasks are installed. Ask before changing any account settings.

Apply the [sender allowlist](allowlist.md) before generating reminders. Exclude dead letters. External filters and schedulers do not inherit the private list. Keep their recipient and sender rules in sync separately. If a scheduler cannot enforce the current list, use a generic calendar prompt to run inbox instead.

- In Gmail, create a filter for configured peer senders and the subject marker. For example, start with `from:api@example.org subject:"PeerDecision"`. Inspect matches and test both initial mail and replies. Apply one shared-purpose label such as PeerDecision. Use native mail alerts with hidden previews. Optionally maintain a separate Pending label manually.
- For an optional Workspace Studio flow, leave matching mail in the inbox. On new mail, check sender and subject, label, notify once and then archive. Avoid an inbox-skipping filter for this flow. Confirm starter behaviour in the target account before relying on it.
- Defer a specific turn with a due time and time zone. Use Gmail snooze when available or a user-managed reminder. Verify the reminder exists before reporting success. If unavailable, return the due time and say it was not scheduled.
- For a lightweight weekday reminder, link a calendar event to the saved search. The event cannot calculate which items are due. Run inbox to evaluate them. A scheduler with approved mailbox access and due-state visibility can instead reconstruct each thread, include archived mail, suppress waiting and closed items and omit deferred turns until due. If due state is inaccessible, use the manual workflow. Never schedule frequent model polling.

See [Gmail filters](https://support.google.com/mail/answer/6579) and [Workspace Studio starters](https://support.google.com/workspace-studio/table/17176961).
