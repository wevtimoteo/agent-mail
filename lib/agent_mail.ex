defmodule AgentMail do
  alias AgentMail.{Inbox, Store, UI, Listener}

  def main(args) do
    case OptionParser.parse(args,
           strict: [source: :string, account: :string, through: :integer, open: :string]
         ) do
      {opts, [mode], []} when mode in ["demo", "inbox", "sync", "listen"] ->
        demo = mode == "demo"
        source = if demo, do: "demo", else: opts[:source]
        account = opts[:account] || if(demo, do: "client@example.org")
        unless source in ["apple", "imap"] or demo, do: usage()
        unless account && String.contains?(account, "@"), do: usage()

        config = %{
          account: account,
          source: source,
          env: [],
          through: to_string(opts[:through] || 5)
        }

        case mode do
          "listen" ->
            Listener.run(config)

          "sync" ->
            case Store.call(config, "sync") do
              :error ->
                IO.puts(:stderr, "Sync failed. Check transport configuration.")
                System.halt(1)

              data ->
                IO.puts("#{length(Inbox.threads(data))} local entries")
            end

          _ ->
            UI.start(config, opts[:open])
        end

      _ ->
        usage()
    end
  end

  defp usage do
    IO.puts(
      :stderr,
      "bin/agent-mail demo [--through 5] | inbox|sync|listen --source apple|imap --account ADDRESS"
    )

    System.halt(2)
  end
end
