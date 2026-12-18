// Run through osascript with an explicitly selected account and folders.
function run(args) {
  const mail = Application("Mail");
  const account = mail.accounts.byName(args[0]);
  const folders = JSON.parse(args[1]);
  const rows = [];
  for (const path of Object.keys(folders)) {
    let box = account;
    for (const name of path.split("/")) box = box.mailboxes.byName(name);
    const matches = box.messages.whose({subject: {_contains: "[PeerDecision]"}})();
    for (const msg of matches) {
      rows.push({
        id: msg.id(), headers: msg.allHeaders(), body: msg.content().toString().slice(0,65536),
        date: msg.dateReceived().toISOString(), sent: folders[path] === "sent"
      });
    }
  }
  return JSON.stringify(rows);
}
