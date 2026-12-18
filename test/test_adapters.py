import contextlib
import json
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "priv"))
import store
import transport


ACCOUNT = "api@example.org"
PEER = "client@example.org"
HEAD = ("From: Client <client@example.org>\r\nTo: api@example.org\r\n"
        "Message-ID: <one@example.org>\r\nSubject: [PeerDecision] Test\r\n")
FOLDERS = {"Inbox": "received", "Sent": "sent"}


class Server:
    capabilities = ("IDLE",)

    def select(self, folder, readonly):
        assert readonly
        self.folder = folder
        return "OK", []

    def uid(self, operation, uid, *fields):
        if operation == "SEARCH":
            return "OK", [b"1" if self.folder == '"Inbox"' else b""]
        assert operation == "FETCH" and "BODY.PEEK" in fields[0]
        return "OK", [(b'1 (INTERNALDATE "12-Jan-2026 10:10:00 +0000"',
                       (HEAD + "\r\nquestion").encode())]

    @contextlib.contextmanager
    def idle(self, duration):
        assert duration == 60
        yield iter([("EXISTS", [b"2"])])


class TestAdapters(unittest.TestCase):
    def test_imap_readonly_and_idle(self):
        client = Server()
        row, = transport.imap_rows(client, FOLDERS)
        self.assertEqual(row["body"], "question")
        self.assertEqual(row["from"], PEER)
        self.assertTrue(transport.idle(client, FOLDERS, 60))
        client.capabilities = ()
        self.assertFalse(transport.idle(client, FOLDERS, 60))

    @patch.dict(os.environ, AGENT_MAIL_APPLE_ACCOUNT="Example", AGENT_MAIL_FOLDERS=json.dumps(FOLDERS))
    @patch("transport.subprocess.run")
    def test_apple_and_unsafe_headers(self, run):
        for header in ("", "Reply-To: outsider@example.org\r\n",
                       "Authentication-Results: example.org; dmarc=fail\r\n",
                       "Authentication-Results: example.org; dmarc (test) = fail\r\n",
                       "Authentication-Results: example.org; spf = fail\r\n",
                       "From: another@example.org\r\n"):
            run.return_value.stdout = json.dumps([dict(headers=HEAD + header, sent=False,
                                                       date="2026-01-12", id=1, body="hello")])
            row, = transport.apple()
            self.assertEqual(row["unsafe"], bool(header))

    def test_bad_charset_does_not_hide_next_message(self):
        class Broken(Server):
            def uid(self, operation, uid, *fields):
                if operation == "SEARCH" and self.folder == '"Inbox"':
                    return "OK", [b"1 2"]
                if uid == b"1":
                    data = HEAD + 'Content-Type: text/plain; charset="nosuchcharset"\r\n\r\nbody'
                    return "OK", [(b'1 (INTERNALDATE "12-Jan-2026 10:00:00 +0000"', data.encode())]
                return super().uid(operation, uid, *fields)
        bad, good = transport.imap_rows(Broken(), FOLDERS)
        self.assertTrue(bad["unsafe"])
        self.assertEqual(good["body"], "question")

    def test_policy_fails_closed(self):
        for config in ({}, {ACCOUNT: ["*@example.org"]}, {ACCOUNT: [PEER, None]}, []):
            self.assertFalse(store.permissions(config, ACCOUNT))
        self.assertEqual(store.permissions({ACCOUNT: ["client@EXAMPLE.ORG"]}, ACCOUNT), {PEER})
        with self.assertRaises(ValueError):
            json.loads('{"a":1,"a":2}', object_pairs_hook=store.unique)

    def test_cache_dedup_revocation_and_recovery(self):
        row, = transport.imap_rows(Server(), FOLDERS)
        with tempfile.TemporaryDirectory() as tmp:
            with contextlib.closing(store.connect(Path(tmp) / "db")) as db:
                store.refresh(db, [row, row], ACCOUNT, {PEER})
                self.assertEqual(len(store.snapshot(db, ACCOUNT, {PEER})), 1)
                dead, = store.snapshot(db, ACCOUNT, set())
                self.assertTrue(dead["dead"])
                self.assertNotIn("body", dead)
                with self.assertRaises(ConnectionError):
                    def fail():
                        yield row
                        raise ConnectionError()
                    store.refresh(db, fail(), ACCOUNT, {PEER})
                self.assertEqual(store.snapshot(db, ACCOUNT, {PEER})[0]["body"], "question")
                store.refresh(db, [row], ACCOUNT, set())
                self.assertNotIn("body", store.snapshot(db, ACCOUNT, {PEER})[0])
                for addr in ("client+alias@example.org", "other@example.org", ""):
                    self.assertTrue(store.classify({**row, "from": addr}, ACCOUNT, {PEER})["dead"])


if __name__ == "__main__":
    unittest.main()
