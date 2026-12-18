defmodule AgentMail.InboxTest do
  use ExUnit.Case, async: true
  alias AgentMail.{Inbox, Listener, Assistant, Store}
  @moduletag :tmp_dir

  setup %{tmp_dir: dir} do
    config = %{account: "client@example.org", source: "demo", through: "5", env: [{"HOME", dir}]}
    %{config: config}
  end

  defp sync(config), do: Store.call(config, "sync", [config.through])

  test "each mailbox reconstructs turns from messages", %{config: config} do
    for {account, expected} <- [
          {"client@example.org",
           ~w(waiting waiting inbox waiting inbox agreements waiting closed)a},
          {"api@example.org", ~w(inbox inbox waiting inbox waiting agreements inbox closed)a}
        ] do
      for {status, i} <- Enum.with_index(expected, 1) do
        assert [%{status: ^status}] =
                 Inbox.threads(sync(%{config | account: account, through: to_string(i)}))
      end
    end
  end

  test "empty and quoted decisions never establish agreement", %{config: config} do
    data = sync(%{config | through: "6"})

    for i <- [4, 5],
        text <- [
          "",
          "   > Agreed",
          "On Monday someone wrote:\n> Agreed",
          "-----Original Message-----\nApproved"
        ] do
      altered =
        update_in(data, ["mail", Access.at(i), "body"], fn body ->
          hd(String.split(body, "\n\n")) <> "\n\n" <> text
        end)

      assert [%{status: :review}] = Inbox.threads(altered)
    end
  end

  test "reopening cannot expose an ambiguous turn to the assistant", %{config: config} do
    data = sync(%{config | through: "7"})

    altered =
      update_in(data, ["mail", Access.at(4), "body"], fn body ->
        hd(String.split(body, "\n\n")) <> "\n\n> quoted decision"
      end)

    assert [%{status: :review, notify: false}] = Inbox.threads(altered)
  end

  test "deferral survives reopening but expires on time", %{config: config} do
    [row] = Inbox.threads(sync(config))
    Store.call(config, "defer", [row.token, "300"])
    cached = Store.call(config, "read")
    assert [%{status: :deferred, notify: false, due: due}] = Inbox.threads(cached)
    assert [%{status: :inbox, notify: true}] = Inbox.threads(cached, due)
    assert [%{status: :agreements}] = Inbox.threads(sync(%{config | through: "6"}))
  end

  test "listener delivers once per pending turn across restarts", %{config: config} do
    notify = fn id ->
      send(self(), {:alert, id})
      :ok
    end

    assert :ok = Listener.tick(config, notify)
    assert_receive {:alert, id}
    assert byte_size(id) == 64
    Listener.tick(config, notify)
    Listener.tick(%{config | through: "6"}, notify)
    refute_received {:alert, _}
  end

  test "terminal controls are stripped and unknown versions need review", %{config: config} do
    data = sync(config)
    bad = Map.put(hd(data["mail"]), "body", "Agent-Mail-Version: 22\n\nhello")
    assert [%{status: :review, notify: false}] = Inbox.threads(%{data | "mail" => [bad]})
    refute Inbox.clean("\e[31mhi\r\n") =~ "\e"
  end

  test "assistant actions use explicit clients, isolated stdin and no mailbox secret", %{
    config: config,
    tmp_dir: dir
  } do
    [row] = Inbox.threads(sync(config))

    for name <- ["claude", "codex"] do
      path = Path.join(dir, name)

      File.write!(path, """
      #!/bin/sh
      test -z "$AGENT_MAIL_IMAP_PASSWORD" || exit 1
      test /dev/stderr -ef /dev/null || exit 1
      echo "$@"
      grep -q 'Client parser blocked' || exit 1
      echo 'selected input received'
      """)

      File.chmod!(path, 0o700)

      env = [
        {"PATH", dir <> ":" <> System.get_env("PATH")},
        {"AGENT_MAIL_IMAP_PASSWORD", "synthetic"}
      ]

      for action <- ["s", "a", "w"] do
        assert {:ok, result} = Assistant.run(row, action, name, env)
        assert result =~ "selected input received"

        assert result =~
                 if(name == "claude", do: "--strict-mcp-config", else: "--ignore-user-config")
      end

      File.write!(path, "#!/bin/sh\nexit 1\n")
      assert Assistant.run(row, "s", name, env) == :error
    end
  end
end
