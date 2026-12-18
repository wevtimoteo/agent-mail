defmodule AgentMail.UI do
  alias AgentMail.{Inbox, Store, Assistant}
  @tabs [:inbox, :waiting, :agreements, :deferred, :closed, :review, :deadletter]

  def start(config, target) do
    state = %{config: config, tab: :inbox, index: 0, query: "", offset: 0, note: "", data: nil}
    state = refresh(state, if(target, do: "read", else: "sync"))

    state =
      if target do
        rows = Inbox.threads(state.data)

        case Enum.find(rows, &(&1.key == target)) do
          nil ->
            %{state | note: "Thread unavailable"}

          row ->
            %{
              state
              | tab: row.status,
                index:
                  Enum.count(
                    Enum.take_while(rows, &(&1.key != target)),
                    &(&1.status == row.status)
                  )
            }
        end
      else
        state
      end

    loop(state)
  end

  defp refresh(state, action, args \\ []) do
    config = state.config

    case Store.call(config, action, if(action == "sync", do: [config.through], else: args)) do
      :error when action == "sync" ->
        refresh(%{state | note: "Sync failed. Showing cache only."}, "read")

      :error ->
        raise "Local storage unavailable"

      data ->
        %{state | data: data}
    end
  end

  defp loop(state) do
    rows = Inbox.threads(state.data)

    visible =
      Enum.filter(rows, fn row ->
        row.status == state.tab and String.contains?(String.downcase(row.title), state.query)
      end)

    index = max(0, min(state.index, length(visible) - 1))
    row = Enum.at(visible, index)
    state = %{state | index: index}
    draw(state, rows, visible, row)

    case IO.gets("\n› ") do
      :eof ->
        :ok

      {:error, _} ->
        :ok

      input ->
        case String.trim(input) do
          "q" -> :ok
          cmd -> loop(command(%{state | note: ""}, row, cmd))
        end
    end
  end

  defp draw(state, rows, visible, row) do
    IO.write(IO.ANSI.clear() <> IO.ANSI.home())

    IO.puts([
      "\e[1;36m AGENT MAIL \e[0m  ",
      state.config.source,
      " · ",
      Inbox.clean(state.config.account)
    ])

    IO.puts(
      Enum.map_join(Enum.with_index(@tabs, 1), "  ", fn {tab, n} ->
        label = "#{n} #{tab} #{Enum.count(rows, &(&1.status == tab))}"
        if tab == state.tab, do: "\e[7m#{label}\e[0m", else: label
      end)
    )

    unless state.data["configured"],
      do: IO.puts("No valid allowed senders. Check allowlist.json.")

    if state.query != "", do: IO.puts("Search: " <> Inbox.clean(state.query))
    IO.puts(state.note)

    visible
    |> Enum.with_index()
    |> Enum.drop(max(0, state.index - 3))
    |> Enum.take(6)
    |> Enum.each(fn {entry, i} ->
      IO.puts([
        if(i == state.index, do: "▸ ", else: "  "),
        String.slice(entry.date, 0, 16),
        "  ",
        String.slice(entry.title, 0, 66)
      ])
    end)

    if row do
      IO.puts(String.duplicate("─", 68))
      if row.status == :deferred, do: IO.puts("Due #{DateTime.from_unix!(row.due)}")

      lines =
        row.messages
        |> Enum.reverse()
        |> Enum.flat_map(fn m ->
          header = if m.type == :deadletter, do: m.id, else: m.from <> " · " <> m.date

          [
            Inbox.clean(header)
            | m.text
              |> String.split("\n")
              |> Enum.flat_map(fn line ->
                case Inbox.clean(line)
                     |> String.graphemes()
                     |> Enum.chunk_every(76)
                     |> Enum.map(&Enum.join/1) do
                  [] -> [""]
                  parts -> parts
                end
              end)
          ]
        end)

      IO.puts(Enum.join(Enum.take(Enum.drop(lines, state.offset), 10), "\n"))
      IO.puts("Line #{state.offset + 1} / #{length(lines)} · newest first")
    else
      IO.puts("No matching threads.")
    end

    IO.puts("1–7 tabs · j/k select · +/- scroll · /query search · r refresh · q quit")
    IO.puts("d MINUTES defer · s summarise · a investigate · w draft reply · Enter to run")
  end

  defp command(state, _, <<n>>) when n in ?1..?7,
    do: %{state | tab: Enum.at(@tabs, n - ?1), index: 0, offset: 0, query: ""}

  defp command(state, _, "j"), do: %{state | index: state.index + 1, offset: 0}
  defp command(state, _, "k"), do: %{state | index: state.index - 1, offset: 0}
  defp command(state, _, "+"), do: %{state | offset: state.offset + 9}
  defp command(state, _, "-"), do: %{state | offset: max(0, state.offset - 9)}

  defp command(state, _, "/" <> query),
    do: %{state | query: String.downcase(query), index: 0, offset: 0}

  defp command(state, _, "r"), do: refresh(%{state | offset: 0}, "sync")

  defp command(state, %{status: :inbox} = row, "d " <> input) do
    case Integer.parse(input) do
      {n, ""} when n in 1..525_600 -> refresh(state, "defer", [row.token, to_string(n * 60)])
      _ -> %{state | note: "Enter 1 to 525600 minutes"}
    end
  end

  defp command(state, %{status: status} = row, cmd)
       when cmd in ["s", "a", "w"] and status not in [:deadletter, :review] do
    fresh = refresh(state, "read")

    if Enum.member?(Inbox.threads(fresh.data), row) do
      Assistant.offer(row, cmd)
      fresh
    else
      %{fresh | note: "Mailbox changed. Review the selection again."}
    end
  end

  defp command(state, _, _), do: refresh(state, "read")
end
