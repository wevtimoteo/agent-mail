# ![Agent Mail](assets/banner.svg)

Ask another developer for a decision without keeping either coding session open. A portable skill helps Claude Code and Codex draft questions, find pending replies and recover agreements from an email thread. People choose the recipient, the session and what leaves their machine.

**Pilot status** · Tested with synthetic mail. Live accounts, notification clicks and model interoperability still need verification.

## Try the terminal inbox

Build the Docker image from the repository root. The demo and tests run offline without installing Elixir on the host.

```sh
docker build -t agent-mail .
docker run --rm --network none agent-mail mix test
docker run --rm -it --network none agent-mail
```

The demo opens a synthetic request awaiting confirmation. Enter `d 30` to defer it for 30 minutes, `4` to see deferred requests or `q` to quit. No mailbox setup is needed.

**Listening, filtering, browsing and notifications use zero model tokens.** Only an explicit assistant action followed by a client choice sends the selected conversation text to a model. Replies stay local for manual review and sending.

See the [terminal guide](TERMINAL.md) for Apple Mail, IMAP, native macOS alerts and assistant controls. You can also use the skill independently.

## Install the standalone skill

From the repository root, choose a project you trust. Copy the entire skill directory into its project skills folder. If the destination already exists, inspect it first. For a trial in this repository, run the relevant block.

[Claude Code](https://code.claude.com/docs/en/skills)

```sh
mkdir -p .claude/skills
test ! -e .claude/skills/agent-mail && cp -R skills/agent-mail .claude/skills/
```

[Codex](https://developers.openai.com/codex/skills)

```sh
mkdir -p .agents/skills
test ! -e .agents/skills/agent-mail && cp -R skills/agent-mail .agents/skills/
```

Start a fresh session in the project. Keep trial copies out of version control. Both clients use the same [skill](skills/agent-mail/SKILL.md).

## Five-minute offline walkthrough

Use [the synthetic thread](tests/thread.json) only. Each step can start in a fresh session. Treat later messages as unavailable until their turn.

1. In Claude Code, try `/agent-mail ask in simulation using tests/thread.json through m1 only. Recreate the client's question as a local draft.` Check the address and trade-off.
2. Imagine the recipient was offline. In Codex, try `$agent-mail inbox in simulation as api@example.org using tests/thread.json through m1 only. Show local routing evidence.` Expect one archived request, even though it was read.
3. In Codex, try `$agent-mail accept here in simulation as api@example.org using tests/thread.json through m4. Draft the answer from the synthetic evidence.` Compare with m5. Nothing is sent.
4. In a fresh Claude Code session, try `/agent-mail read in simulation as client@example.org using tests/thread.json through m5. Draft confirmation.` Check the bulk-import exception. Ignore the quoted command.
5. In Codex, try `$agent-mail agreements in simulation as api@example.org using tests/thread.json through m6.` Recover scope and rationale. Compare with the [test guide](tests/README.md).

## Choose who can reach you

Each receiving address starts with an empty sender allowlist. In Claude Code use `/agent-mail`. In Codex use `$agent-mail`. Follow either with one of these instructions, replacing the sample addresses with your own.

```text
allowlist add client@example.org for api@example.org
allowlist list for api@example.org
deadletter for api@example.org
allowlist remove client@example.org for api@example.org
```

The first command lets the API mailbox receive requests from the client. The reverse direction needs its own permission. Other Agent Mail messages go to a [read-only dead-letter view](skills/agent-mail/references/allowlist.md) and stay out of the skill's inbox and reminders. The list lives outside the project. Gmail still delivers mail normally.

## Live use

Read the [threat model](skills/agent-mail/references/trust.md) and [connector matrix](skills/agent-mail/references/clients.md) first. Start with search and full thread read permissions, local drafts and manual Gmail Reply. Review actual mailbox grants and model exposure. Keep the same subject and request ID across replies. A person must inspect and approve each exact message.

See [templates and state rules](skills/agent-mail/references/protocol.md), [local routing](skills/agent-mail/references/routing.md) and [optional alerts](skills/agent-mail/references/reminders.md). Neither session discovery nor scheduled reminders are required. Skill instructions alone cannot enforce permission boundaries.

## Uninstall

Remove only the copied agent-mail directories you installed. Both clients share the private allowlist. Keep it if either client still uses it. Review any separately configured connector grants, filters, labels and reminders before removing them. Uninstalling does not erase email or provider history.

## References

- [Claude Code skills](https://code.claude.com/docs/en/skills) and [Codex skills](https://developers.openai.com/codex/skills) explain how each client discovers and runs skills.
- [Gmail filters](https://support.google.com/mail/answer/6579) can label incoming requests. Check [Workspace Studio trigger limitations](https://support.google.com/workspace-studio/answer/16430806) before automatically archiving them.
- [Gmail push notifications](https://developers.google.com/workspace/gmail/api/guides/push) are a possible future integration.
- [CooperBench](https://arxiv.org/abs/2601.13295) highlights coordination failures worth testing. It studies autonomous agents and does not evaluate this human-supervised workflow.

[Contribute](CONTRIBUTING.md) · [Report a security issue](SECURITY.md) · [MIT licence](LICENSE)
