"""Read-only transport adapters. Only called by explicit live operations."""
import contextlib
import datetime
import email
from email import policy
import imaplib
import json
import os
from pathlib import Path
import re
import ssl
import subprocess
import sys
import time


def folders():
    mapping = json.loads(os.environ["AGENT_MAIL_FOLDERS"])
    if not isinstance(mapping, dict) or set(mapping.values()) != {"received", "sent"}:
        raise ValueError("configure received and sent folders")
    return mapping


def mailbox(header):
    if header is None or header.defects or len(header.addresses) != 1:
        return ""
    return header.addresses[0].addr_spec


def failed_auth(header):
    # Strip nested comments before comparing method and result tokens.
    text = str(header)
    for _ in range(12):
        if "(" not in text:
            break
        text = re.sub(r"\([^()]*\)", " ", text)
    return "(" in text or re.search(r"\b(?:dmarc|dkim|spf)\s*(?:/\s*\d+\s*)?=\s*fail\b", text, re.I)


def envelope(msg, sent, date, fallback):
    sender = mailbox(msg["From"])
    unsafe = (len(msg.get_all("From", [])) != 1 or len(msg.get_all("To", [])) != 1
              or len(msg.get_all("Reply-To", [])) > 1 or msg["Cc"] is not None
              or (msg["Reply-To"] is not None and mailbox(msg["Reply-To"]) != sender)
              or len(msg.get_all("Message-ID", [])) != 1
              or any(failed_auth(h) for h in msg.get_all("Authentication-Results", [])))
    return {"messageId": str(msg["Message-ID"] or fallback), "date": date,
            "from": sender, "to": mailbox(msg["To"]), "unsafe": unsafe, "sent": sent,
            "subject": str(msg["Subject"] or ""), "body": ""}


def apple():
    script = Path(__file__).with_name("mail.js")
    raw = subprocess.run(["/usr/bin/osascript", "-l", "JavaScript", str(script),
                          os.environ["AGENT_MAIL_APPLE_ACCOUNT"], json.dumps(folders())],
                         capture_output=True, check=True, timeout=90)
    for item in json.loads(raw.stdout):
        msg = email.message_from_string(item["headers"], policy=policy.default)
        row = envelope(msg, item["sent"], item["date"], str(item["id"]))
        row["body"] = item["body"]
        yield row


@contextlib.contextmanager
def session(account):
    client = imaplib.IMAP4_SSL(os.environ["AGENT_MAIL_IMAP_HOST"], timeout=30,
                               ssl_context=ssl.create_default_context())
    try:
        user = os.environ.get("AGENT_MAIL_IMAP_USER", account)
        if "AGENT_MAIL_IMAP_TOKEN" in os.environ:
            token = os.environ["AGENT_MAIL_IMAP_TOKEN"]
            client.authenticate("XOAUTH2", lambda challenge: b"" if challenge else
                                f"user={user}\x01auth=Bearer {token}\x01\x01".encode())
        else:
            client.login(user, os.environ["AGENT_MAIL_IMAP_PASSWORD"])
        yield client
    finally:
        client.logout()


def select(client, folder):
    if any(c in folder for c in '\r\n"\\'):
        raise ValueError()
    if client.select('"' + folder + '"', readonly=True)[0] != "OK":
        raise ValueError()


def imap_rows(client, mapping):
    for folder, kind in mapping.items():
        select(client, folder)
        status, result = client.uid("SEARCH", None, "SUBJECT", '"[PeerDecision]"')
        if status != "OK":
            raise ValueError()
        for uid in result[0].split():
            status, parts = client.uid("FETCH", uid, "(INTERNALDATE BODY.PEEK[]<0.262144>)")
            if status != "OK":
                raise ValueError()
            meta, data = next(p for p in parts if isinstance(p, tuple))
            dt = imaplib.Internaldate2tuple(meta)
            date = datetime.datetime.fromtimestamp(time.mktime(dt), datetime.timezone.utc)
            msg = email.message_from_bytes(data, policy=policy.default)
            row = envelope(msg, kind == "sent", date.isoformat(), folder + ":" + uid.decode())
            try:
                part = msg.get_body(preferencelist=("plain",))
                if part and len(data) < 262144:
                    row["body"] = part.get_content(errors="strict")
            except (LookupError, ValueError, TypeError):
                row["unsafe"] = True
            yield row


def fetch(source, account):
    if source == "apple":
        return list(apple())
    if source != "imap":
        raise ValueError()
    with session(account) as client:
        return list(imap_rows(client, folders()))


def idle(client, mapping, seconds):
    if not hasattr(client, "idle") or "IDLE" not in client.capabilities:
        return False
    folder = next(k for k,v in mapping.items() if v == "received")
    select(client, folder)
    with client.idle(duration=seconds) as events:
        next(iter(events), None)
    return True


if __name__ == "__main__":
    try:
        with session(sys.argv[1]) as client:
            if not idle(client, folders(), int(sys.argv[2])):
                sys.exit(1)
    except Exception:
        sys.exit(1)
