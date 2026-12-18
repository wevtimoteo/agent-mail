"""Private, per-account snapshot. Only sync touches a mail provider."""
import contextlib
import hashlib
import json
import os
from pathlib import Path
import sqlite3
import sys
import time

ROOT = Path(__file__).resolve().parent.parent
HOME = Path.home() / ".config" / "agent-mail"


def address(value):
    if not isinstance(value, str) or value.count("@") != 1:
        raise ValueError("address")
    local, domain = value.split("@")
    if not local or not domain or any(c in value for c in " \t\r\n<>*,"):
        raise ValueError("address")
    return local + "@" + domain.lower()


def unique(pairs):
    result = dict(pairs)
    if len(result) != len(pairs):
        raise ValueError("duplicate key")
    return result


def permissions(config, account):
    try:
        if not isinstance(config, dict):
            raise ValueError()
        mapping = {}
        for recipient, senders in config.items():
            key = address(recipient)
            if key in mapping or not isinstance(senders, list):
                raise ValueError()
            mapping[key] = {address(sender) for sender in senders}
        return mapping.get(account, set())
    except ValueError:
        return set()


def policy(source, account, demo):
    if source == "demo":
        return permissions(demo["allowlist"], account)
    try:
        raw = (HOME / "allowlist.json").read_text()
        return permissions(json.loads(raw, object_pairs_hook=unique), account)
    except (OSError, ValueError):
        return set()


def classify(row, account, allowed):
    message = {k: row.get(k, "") for k in ("messageId", "date", "from")}
    try:
        sender, recipient = address(row["from"]), address(row["to"])
        sent = row.get("sent") is True
        if row.get("unsafe") or not row["messageId"]:
            raise ValueError()
        if sent:
            if sender != account or recipient not in allowed:
                return None
        elif recipient != account or sender not in allowed:
            raise ValueError()
        message.update(peer=recipient if sent else sender, sent=sent,
                       body=row["body"][:65536], subject=row["subject"])
    except (KeyError, ValueError):
        message["dead"] = True
    return message


def snapshot(db, account, allowed):
    result = []
    for (raw,) in db.execute("SELECT data FROM mail ORDER BY seq"):
        row = json.loads(raw)
        if row.get("dead"):
            result.append(row)
        elif row["peer"] in allowed:
            result.append(row)
        elif not row["sent"]:
            result.append(dict(messageId=row["messageId"], date=row["date"],
                               **{"from": row["from"]}, dead=True))
    return result


def refresh(db, rows, account, allowed):
    messages = {}
    for row in rows:
        if "[PeerDecision]" not in row.get("subject", ""):
            continue
        msg = classify(row, account, allowed)
        if msg:
            key = (msg["messageId"], msg.get("peer"), msg.get("sent"))
            messages.setdefault(key, msg)
    ordered = sorted(messages.values(), key=lambda m: m["date"])
    with db:
        db.execute("DELETE FROM mail")
        db.executemany("INSERT INTO mail(data) VALUES(?)", [(json.dumps(m),) for m in ordered])


def connect(path):
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    db = sqlite3.connect(path, timeout=10)
    db.executescript("""
        CREATE TABLE IF NOT EXISTS mail(seq INTEGER PRIMARY KEY, data TEXT);
        CREATE TABLE IF NOT EXISTS reminders(id TEXT PRIMARY KEY, due INTEGER, notified INTEGER);
    """)
    return db


def run(args):
    source, account, command, *values = args
    account = address(account)
    demo = json.loads((ROOT / "tests/thread.json").read_text()) if source == "demo" else {}
    allowed = policy(source, account, demo)
    filename = hashlib.sha256((source + ":" + account).encode()).hexdigest()
    with contextlib.closing(connect(HOME / "state" / (filename + ".sqlite3"))) as db:
        if command == "sync":
            if demo:
                rows = [dict(m, subject=demo["subject"],
                             sent=m["messageId"] in demo["sentByMailbox"][account])
                        for m in demo["messages"][:int(values[0])]]
            else:
                sys.path.insert(0, str(ROOT / "priv"))
                import transport
                rows = transport.fetch(source, account)
            refresh(db, rows, account, allowed)
        elif command == "defer":
            with db:
                db.execute("INSERT OR REPLACE INTO reminders VALUES(?,?,0)",
                           (values[0], int(time.time()) + int(values[1])))
        elif command == "notified":
            with db:
                db.execute("INSERT OR REPLACE INTO reminders VALUES(?,0,1)", (values[0],))
        elif command != "read":
            raise ValueError()
        return {"mail": snapshot(db, account, allowed),
                "configured": bool(allowed),
                "reminders": {key: [due, sent] for key, due, sent in
                              db.execute("SELECT id,due,notified FROM reminders")}}


if __name__ == "__main__":
    os.umask(0o077)
    try:
        print(json.dumps(run(sys.argv[1:])))
    except Exception as error:
        sys.exit("Mailbox operation failed (" + type(error).__name__ + ")")
