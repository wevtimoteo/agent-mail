defmodule AgentMail.Listener do
  alias AgentMail.{Inbox, Store}
  @app "_build/AgentMail.app/Contents/MacOS/AgentMail"

  def run(config) do
    notify =
      if :os.type() == {:unix, :darwin} do
        unless File.exists?(@app), do: raise("Run bin/build-notifier first")

        port =
          Port.open(
            {:spawn_executable, Path.expand(@app)},
            [
              :binary,
              :exit_status,
              {:line, 256},
              {:args, [Path.expand("bin/agent-mail"), config.source, config.account]},
              {:env, [{~c"AGENT_MAIL_IMAP_PASSWORD", false}, {~c"AGENT_MAIL_IMAP_TOKEN", false}]}
            ]
          )

        fn key -> deliver(port, key) end
      else
        fn _ ->
          IO.puts("Agent Mail · New decision request")
          :ok
        end
      end

    loop(config, notify)
  end

  defp deliver(port, key) do
    Port.command(port, key <> "\n")

    receive do
      {^port, {:data, {:eol, "ok"}}} -> :ok
      {^port, {:data, _}} -> :error
      {^port, {:exit_status, _}} -> raise "Notification helper stopped"
    after
      60_000 -> raise "Notification helper did not respond"
    end
  end

  def tick(config, notify) do
    case Store.call(config, "sync", [config.through]) do
      :error ->
        :error

      snapshot ->
        for row <- Inbox.threads(snapshot), row.notify do
          case notify.(row.key) do
            :ok -> Store.call(config, "notified", [row.token])
            :error -> IO.puts(:stderr, "Notification failed. Check notification permissions.")
          end
        end

        :ok
    end
  end

  defp loop(config, notify) do
    case tick(config, notify) do
      :error ->
        IO.puts(:stderr, "Mailbox unavailable. Retrying in one minute.")
        Process.sleep(60_000)

      :ok ->
        unless config.source == "imap" and idle?(config), do: Process.sleep(60_000)
    end

    loop(config, notify)
  end

  defp idle?(config) do
    AgentMail.IMAP.session(
      config.account,
      &AgentMail.IMAP.idle(&1, AgentMail.Transport.folders())
    )
  rescue
    _ -> false
  end
end
