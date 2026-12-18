defmodule AgentMail.AdaptersTest do
  use ExUnit.Case, async: true
  alias AgentMail.{Envelope, IMAP, Policy, Store, Inbox}
  @account "api@example.org"
  @peer "client@example.org"

  test "verified IMAP connections have a trust store" do
    assert [_ | _] = :public_key.cacerts_get()
  end

  @date "2026-01-12T10:00:00Z"
  @headers "From: Client <client@example.org>\r\nTo: api@example.org\r\nMessage-ID: <one@example.org>\r\nSubject: [PeerDecision] Test\r\n"

  defp apple(extra \\ "") do
    Envelope.apple(%{
      "headers" => @headers <> extra,
      "date" => @date,
      "sent" => false,
      "id" => 42,
      "body" => "question"
    })
  end

  test "both adapters recognise encoded subjects before filtering" do
    subject = "[PeerDecision] Test"
    headers = String.replace(@headers, subject, "=?UTF-8?B?" <> Base.encode64(subject) <> "?=")

    item = %{
      "id" => 1,
      "sent" => false,
      "date" => @date,
      "headers" => headers,
      "body" => "question"
    }

    for row <- [
          Envelope.apple(item),
          Envelope.imap(headers <> "\r\nquestion", false, @date, "one")
        ] do
      assert [%{"subject" => ^subject, "body" => "question"}] =
               Policy.filter([row], @account, MapSet.new([@peer]))
    end
  end

  test "reject ambiguous headers and failed authentication even with comments and spaces" do
    row = apple()
    refute row["unsafe"]
    assert row["from"] == @peer

    for header <- [
          "Reply-To: outsider@example.org",
          "Authentication-Results: example.org; dmarc=fail",
          "Authentication-Results: example.org; dmarc (test) = fail",
          "Authentication-Results: example.org; spf = fail",
          "From: another@example.org",
          "Cc: other@example.org"
        ] do
      assert apple(header)["unsafe"]
    end
  end

  test "permissions deny invalid, ambiguous and missing entries and preserve local part" do
    for input <- [
          "[]",
          "invalid",
          "{}",
          ~s({"api@example.org":["*@example.org"]}),
          ~s({"api@example.org":["client@example.org",null]}),
          ~s({"api@example.org":[],"api@example.org":["client@example.org"]}),
          ~s({"api@EXAMPLE.org":[],"api@example.org":["client@example.org"]})
        ] do
      assert Policy.permissions(input, @account) == MapSet.new()
    end

    assert Policy.permissions(~s({"api@EXAMPLE.org":["client@EXAMPLE.ORG"]}), @account) ==
             MapSet.new([@peer])
  end

  test "deduplicate and exclude aliases, unapproved addresses and bodies after revocation" do
    row = apple()
    allowed = MapSet.new([@peer])
    assert [accepted] = Policy.filter([row, row], @account, allowed)
    assert accepted["body"] == "question"
    assert [dead] = Policy.visible([accepted], MapSet.new())
    assert dead["dead"]
    refute Map.has_key?(dead, "body")

    for sender <- ["client+alias@example.org", "Client@example.org", "other@example.org", ""] do
      assert [%{"dead" => true}] = Policy.filter([%{row | "from" => sender}], @account, allowed)
    end
  end

  @tag :tmp_dir
  test "read previous SQLite schema and preserve cached mail when sync fails", %{tmp_dir: home} do
    alias Exqlite.Sqlite3, as: DB
    root = Path.join(home, ".config/agent-mail")
    File.mkdir_p!(Path.join(root, "state"))
    path = Path.join([root, "state", Inbox.hash("apple:" <> @account) <> ".sqlite3"])
    config = %{source: "apple", account: @account, env: [{"HOME", home}]}
    File.write!(Path.join(root, "allowlist.json"), JSON.encode!(%{@account => [@peer]}))
    {:ok, db} = DB.open(path)

    :ok =
      DB.execute(db, """
      CREATE TABLE mail(seq INTEGER PRIMARY KEY, data TEXT);
      CREATE TABLE reminders(id TEXT PRIMARY KEY, due INTEGER, notified INTEGER);
      INSERT INTO reminders VALUES('turn',42,0);
      INSERT INTO mail(data) VALUES('{"peer":"client@example.org","sent":false,"body":"cached"}');
      """)

    DB.close(db)
    failed_source = Map.put(config, :fetch, fn "apple", @account -> raise "disconnected" end)
    assert :error = Store.call(failed_source, "sync")

    assert %{"mail" => [%{"body" => "cached"}], "reminders" => %{"turn" => [42, 0]}} =
             Store.call(config, "read")

    File.write!(Path.join(root, "allowlist.json"), "{}")
    assert %{"mail" => [%{"dead" => true}]} = Store.call(config, "read")
  end

  test "multipart message selects decoded plain text" do
    raw =
      @headers <>
        "Content-Type: multipart/alternative; boundary=parts\r\n\r\n" <>
        "--parts\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Transfer-Encoding: base64\r\n\r\n" <>
        Base.encode64("question") <>
        "\r\n--parts\r\nContent-Type: text/html\r\n\r\n<b>html</b>\r\n--parts--\r\n"

    assert %{"body" => "question", "unsafe" => false} = Envelope.imap(raw, false, @date, "one")
  end

  # A scripted wire peer exercises the same parser as the TLS socket, without a mailbox.
  defmodule Peer do
    def send_line(pid, cmd) do
      send(pid, {:sent, cmd})
      :ok
    end

    def read_line(_, _) do
      receive do
        {:line, data} -> {:ok, data <> "\r\n"}
      after
        0 -> raise "Unexpected read"
      end
    end

    def literal(_, size) do
      receive do
        {:literal, bytes} when byte_size(bytes) == size -> bytes
      after
        0 -> raise "Unexpected literal"
      end
    end
  end

  defp lines(list), do: Enum.each(list, &send(self(), {:line, &1}))

  test "read-only UID search and bounded fetch tolerate malformed charset before a valid message" do
    lines(["A OK examined", "* SEARCH 1 2", "A OK found"])

    for {id, body} <- [
          {1, "Content-Type: text/plain; charset=nosuchcharset\r\n\r\nbody"},
          {2, "\r\nquestion"}
        ] do
      data = @headers <> body

      lines([
        "* #{id} FETCH (INTERNALDATE \"12-Jan-2026 07:00:00 -0300\" BODY[]<0> {#{byte_size(data)}}"
      ])

      send(self(), {:literal, data})
      lines([")", "A OK fetched"])
    end

    [bad, good] = IMAP.fetch({Peer, self()}, %{"Inbox" => "received"})
    assert bad["unsafe"]
    assert good["date"] == @date
    assert good["body"] == "question"
    assert_received {:sent, ~s(A EXAMINE "Inbox")}
    assert_received {:sent, ~s(A UID SEARCH SUBJECT "[PeerDecision]")}
    assert_received {:sent, "A UID FETCH 2 (INTERNALDATE BODY.PEEK[]<0.262144>)"}
  end

  test "idle wakes on new mail and falls back if unsupported" do
    folders = %{"Inbox" => "received"}

    lines([
      "* CAPABILITY IMAP4rev1 IDLE",
      "A OK ready",
      "A OK examined",
      "+ idling",
      "* 2 EXISTS",
      "A OK done"
    ])

    assert IMAP.idle({Peer, self()}, folders)
    assert_received {:sent, "A IDLE"}
    assert_received {:sent, "DONE"}
    lines(["* CAPABILITY IMAP4rev1", "A OK ready"])
    refute IMAP.idle({Peer, self()}, folders)
  end
end
