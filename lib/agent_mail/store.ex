defmodule AgentMail.Store do
  @moduledoc "Private per-account SQLite snapshots shared by the listener and terminal."
  alias AgentMail.{Inbox, Policy, Transport}
  alias Exqlite.Sqlite3, as: SQL

  def call(config, action, args \\ []) do
    account = Policy.address(config.account) || raise ArgumentError
    home = Map.get(Map.new(config.env), "HOME", System.user_home!())
    root = Path.join([home, ".config", "agent-mail"])
    fixture = if config.source == "demo", do: File.read!("tests/thread.json") |> JSON.decode!()

    # Fetch outside the write transaction. On failure retain the previous snapshot.
    rows =
      if action == "sync" do
        if fixture do
          sent = Map.fetch!(fixture["sentByMailbox"], account)

          fixture["messages"]
          |> Enum.take(String.to_integer(hd(args)))
          |> Enum.map(fn row ->
            Map.merge(row, %{"sent" => row["messageId"] in sent, "subject" => fixture["subject"]})
          end)
        else
          fetch = Map.get(config, :fetch, &Transport.fetch/2)
          fetch.(config.source, account)
        end
      end

    allowed =
      if fixture do
        Policy.permissions(JSON.encode!(fixture["allowlist"]), account)
      else
        case File.read(Path.join(root, "allowlist.json")) do
          {:ok, json} -> Policy.permissions(json, account)
          _ -> MapSet.new()
        end
      end

    dir = Path.join(root, "state")
    File.mkdir_p!(dir)
    File.chmod!(dir, 0o700)
    path = Path.join(dir, Inbox.hash(config.source <> ":" <> account) <> ".sqlite3")
    {:ok, db} = SQL.open(path)

    try do
      File.chmod!(path, 0o600)

      :ok =
        SQL.execute(db, """
        PRAGMA busy_timeout=10000;
        CREATE TABLE IF NOT EXISTS mail(seq INTEGER PRIMARY KEY, data TEXT);
        CREATE TABLE IF NOT EXISTS reminders(id TEXT PRIMARY KEY, due INTEGER, notified INTEGER);
        """)

      case action do
        "sync" ->
          replace(db, Policy.filter(rows, account, allowed))

        "defer" ->
          [token, seconds] = args

          query(db, "INSERT OR REPLACE INTO reminders VALUES(?,?,0)", [
            token,
            System.system_time(:second) + String.to_integer(seconds)
          ])

        "notified" ->
          query(db, "INSERT OR IGNORE INTO reminders VALUES(?,0,1)", args)

          query(
            db,
            "UPDATE reminders SET notified=1 WHERE id=? AND due<=?",
            args ++ [System.system_time(:second)]
          )

        "read" ->
          :ok
      end

      messages =
        for [data] <- query(db, "SELECT data FROM mail ORDER BY seq"), do: JSON.decode!(data)

      reminders =
        for [id, due, notified] <- query(db, "SELECT id,due,notified FROM reminders"),
            into: %{},
            do: {id, [due, notified]}

      %{
        "mail" => Policy.visible(messages, allowed),
        "configured" => MapSet.size(allowed) > 0,
        "reminders" => reminders
      }
    after
      SQL.close(db)
    end
  rescue
    _ -> :error
  end

  defp replace(db, rows) do
    :ok = SQL.execute(db, "BEGIN IMMEDIATE; DELETE FROM mail;")
    for row <- rows, do: query(db, "INSERT INTO mail(data) VALUES(?)", [JSON.encode!(row)])
    :ok = SQL.execute(db, "COMMIT")
  end

  defp query(db, sql, params \\ []) do
    {:ok, stmt} = SQL.prepare(db, sql)

    try do
      :ok = SQL.bind(stmt, params)
      {:ok, rows} = SQL.fetch_all(db, stmt)
      rows
    after
      SQL.release(db, stmt)
    end
  end
end
