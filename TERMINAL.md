# Terminal inbox

Run from a trusted clone. The Docker image contains Elixir, OTP, the SQLite adapter and the mail parser. Listening requires no tmux, hosted service or model. The standalone skill remains independent.

## Explore offline

```sh
docker build -t agent-mail .
docker run --rm --network none agent-mail mix test
docker run --rm -it --network none agent-mail
docker run --rm -it --network none agent-mail bin/agent-mail demo --account api@example.org --through 1
docker run --rm -it --network none agent-mail bin/agent-mail demo --through 6
```

The three demos show a confirmation due, the original API question and an agreement. They use a separate snapshot and the fixture's allowlist. Rebuild after changing source files. To keep deferrals between container runs, add `-v agent-mail-state:/home/inbox/.config/agent-mail` before the image name.

Docker runs Linux. It cannot control Apple Mail, display native macOS alerts or access host model clients. For those features, run natively on macOS with Elixir 1.18+ and OTP 27+ and run `mix deps.get` first. The remaining commands use the native launcher. The demo never contacts a mailbox. Choosing an installed assistant can still use a real model.

Enter a command followed by Return.

| Command | Action |
| --- | --- |
| 1 to 7 | Inbox, waiting, agreements, deferred, closed, review or dead letters |
| j / k | Select next or previous conversation |
| + / - | Scroll text, newest turn first |
| /word | Filter subjects in this tab. Enter a slash alone to clear. |
| d 30 | Defer the pending turn for 30 minutes |
| r | Refresh the selected source. Return alone reloads cached state. |
| s / a / w | Summarise, analyse assumptions and suggest checks, or draft a reply |
| q | Quit |

The terminal projects the [version 1 fields](skills/agent-mail/references/protocol.md) in the exact template order. It groups by peer, project and request ID. Use stable subjects and unique IDs. Treat the status as a suggestion. Verify the original conversation before relying on a decision. The terminal cannot infer consent or distinguish every quoted block, revision or informal answer.

## Configure a mailbox

Use dedicated test accounts with consent. Set the [private sender allowlist](skills/agent-mail/references/allowlist.md) first. Missing or invalid entries permit no inbound senders. Use one exact address and one peer per thread. Only include folders belonging to the chosen account. Include the inbox, any archive receiving these messages and a dedicated sent folder. Never mark a shared folder as sent.

The reader searches for `[PeerDecision]`. It reads message content into local memory before filtering. Only accepted conversations and minimal dead-letter metadata enter the SQLite snapshot under `~/.config/agent-mail/state/`. This cache is private to the OS user and unencrypted. A fresh sync replaces its message snapshot. Revocation hides cached bodies on the next read. Refresh to reclassify old messages after adding a peer. Do not rely on an address match to prove identity.

### Apple Mail

Enable scripting only for a trusted terminal when macOS prompts. Mail must have access to the account and locally available messages. Use its actual account and mailbox names. Separate nested folders with a slash.

```sh
export AGENT_MAIL_APPLE_ACCOUNT='Example'
export AGENT_MAIL_FOLDERS='{"Inbox":"received","Archive":"received","Sent":"sent"}'
bin/agent-mail inbox --source apple --account api@example.org
```

The JavaScript for Automation adapter queries Mail directly. It never reads a password, installs a rule or sends a message.

### IMAP

Use a provider that permits IMAP over verified TLS on port 993. Supply a short-lived OAuth access token as `AGENT_MAIL_IMAP_TOKEN` or an app password as `AGENT_MAIL_IMAP_PASSWORD` through a trusted local secret manager. Keep values out of shell history and the repository. Tokens take precedence. Restart with a fresh token when it expires. Set `AGENT_MAIL_IMAP_USER` if the login differs from the selected address.

```sh
export AGENT_MAIL_IMAP_HOST=imap.example.org
export AGENT_MAIL_FOLDERS='{"INBOX":"received","Archive":"received","Sent":"sent"}'
bin/agent-mail sync --source imap --account api@example.org
bin/agent-mail inbox --source imap --account api@example.org
```

To use IMAP in Docker, pass only the required environment variables and mount the allowlist read-only. The image runs as UID 10001. Make sure it can read the mounted file. A live connection requires network access.

```sh
docker run --rm -it -e AGENT_MAIL_IMAP_HOST -e AGENT_MAIL_FOLDERS \
  -e AGENT_MAIL_IMAP_TOKEN -e AGENT_MAIL_IMAP_PASSWORD -e AGENT_MAIL_IMAP_USER \
  -v agent-mail-state:/home/inbox/.config/agent-mail \
  -v "$HOME/.config/agent-mail/allowlist.json:/home/inbox/.config/agent-mail/allowlist.json:ro" \
  agent-mail bin/agent-mail inbox --source imap --account api@example.org
```

Use ASCII IMAP folder names as exposed by the server. The client selects folders read-only and uses BODY.PEEK. It reads at most 256 KiB per matching message. Oversized or HTML-only messages need manual review. Unsupported character sets go to dead letters. Missing folders, unsupported authentication and network errors can limit coverage. On sync failure the inbox reports cached results.

## Listen without a model

On macOS, build the local notification app with Swift and the command line developer tools. Run the listener in a separate terminal with the same mailbox configuration.

```sh
bin/build-notifier
bin/agent-mail listen --source apple --account api@example.org
```

For IMAP substitute `imap` for `apple`. Run one listener per mailbox. Leave it running and stop with Control-C. No service is installed. The first successful sync can alert on existing pending turns. The helper requests notification access when first needed. It posts a generic alert without sender or body. While the listener runs, clicking opens the cached thread through the default macOS handler for .command files. The login shell needs Mix on PATH. Other platforms print a generic notice.

The listener reconciles configured folders on startup and roughly once a minute. IMAP IDLE can wake it earlier on one received folder when supported. This is a full scan of matching messages, intended for small pilot mailboxes. Network and CPU costs remain even though model usage is zero. Delivery records suppress repeat notices across restarts. A crash between delivery and recording can repeat an alert.

## Ask an assistant

Review the thread before choosing an action. At the second prompt, type `claude` or `codex` to authorise sharing the selected thread text, including quoted history. Return cancels. The app supplies the bundled skill and protocol to the installed CLI over standard input. Sign in separately. Model usage and provider retention policies apply.

The CLI runs in a fresh temporary directory with restricted tool flags. These flags do not guarantee isolation from host policies or managed extensions. Use a trusted client. The investigation action analyses the conversation only. For repository access, use the standalone skill in a session you select. Copy any reviewed draft into your mail client's Reply action and check recipients before sending. No transport has a send operation.

## Verify and remove

Run the Docker `mix test` command above. All tests use synthetic data and local doubles. For a live pilot check permissions, folder coverage, offline recovery, one notification per pending turn, click-through and manual reply with consenting accounts. Separately verify the model's actual access before sharing sensitive text.

To uninstall, stop the listener and remove the local build. Review cached state, allowlist and macOS permissions separately. The standalone skill shares the allowlist.
