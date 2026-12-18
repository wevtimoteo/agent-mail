defmodule AgentMail.Inbox do
  @moduledoc "Pure projection of a local mailbox snapshot into decisions and due turns."

  def clean(text), do: String.replace(text, ~r/[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]/u, " ")

  def hash(value), do: :crypto.hash(:sha256, value) |> Base.encode16(case: :lower)

  def threads(snapshot, now \\ System.system_time(:second)) do
    snapshot["mail"]
    |> Enum.map(&parse/1)
    |> Enum.group_by(& &1.key)
    |> Enum.map(fn {key, messages} ->
      last = List.last(messages)

      state =
        case Enum.reduce(messages, :initial, &transition/2) do
          :initial -> :review
          :confirm_in -> :inbox
          :confirm_out -> :waiting
          other -> other
        end

      turn = Enum.find(Enum.reverse(messages), last, &(&1.type != {"reply", "acknowledged"}))
      token = hash(key <> ":" <> turn.id)
      [due, notified] = Map.get(snapshot["reminders"], token, [0, 0])
      status = if state == :inbox and due > now, do: :deferred, else: state

      %{
        key: key,
        messages: messages,
        token: token,
        status: status,
        title: last.title,
        date: last.date,
        due: due,
        notify: status == :inbox and notified == 0
      }
    end)
    |> Enum.sort_by(& &1.date, :desc)
  end

  defp parse(%{"dead" => true} = row) do
    %{
      key: hash("dead:" <> row["messageId"]),
      id: row["messageId"],
      date: row["date"],
      title: clean(row["from"]),
      type: :deadletter,
      text: "Unapproved or ambiguous envelope"
    }
  end

  defp parse(row) do
    body = String.replace(row["body"], "\r\n", "\n")

    {meta, text} =
      case String.split(body, "\n\n", parts: 2) do
        [head, text] -> {head, text}
        _ -> {"", body}
      end

    base = %{
      id: row["messageId"],
      date: row["date"],
      title: clean(row["subject"]),
      from: clean(row["from"]),
      sent: row["sent"],
      text: text
    }

    case Regex.run(
           ~r/\AAgent-Mail-Version: 1\nRequest-ID: ([a-zA-Z0-9-]{8,80})\nType: ([a-z]+)\nProject: ([\w.-]+)\nStatus: ([a-z]+)\nOrigin: [^\n]+\z/,
           meta
         ) do
      [_, id, type, project, status] ->
        Map.merge(base, %{
          key: hash(JSON.encode!([row["peer"], project, id])),
          request: id,
          project: project,
          type: if(authored?(text), do: {type, status}, else: :review)
        })

      _ ->
        Map.merge(base, %{key: hash("review:" <> base.id), type: :review})
    end
  end

  defp authored?(text) do
    text
    |> String.split("\n")
    |> Enum.map(&String.trim/1)
    |> Enum.take_while(
      &(not Regex.match?(
          ~r/^(?:>|On .+wrote:|--$|-+ *(?:Original Message|Forwarded message)|From:)/i,
          &1
        ))
    )
    |> Enum.any?(&Regex.match?(~r/[\p{L}\p{N}]/u, &1))
  end

  defp transition(_, :review), do: :review
  defp transition(%{type: :deadletter}, _), do: :deadletter
  defp transition(%{type: {"reply", "acknowledged"}}, state), do: state

  defp transition(%{type: {"reply", "confirmed"}, sent: sent}, previous)
       when (sent and previous == :confirm_in) or (not sent and previous == :confirm_out),
       do: :agreements

  defp transition(%{type: {"reply", "rejected"}, text: reason}, _) do
    if String.trim(reason) == "", do: :review, else: :closed
  end

  defp transition(%{type: {"decision", "answered"}, sent: sent}, previous)
       when (sent and previous == :inbox) or (not sent and previous == :waiting),
       do: if(sent, do: :confirm_out, else: :confirm_in)

  defp transition(%{type: {type, "open"}, sent: sent}, _)
       when type in ["question", "proposal", "clarification"],
       do: if(sent, do: :waiting, else: :inbox)

  defp transition(%{type: {"reply", "clarified"}, sent: sent}, _),
    do: if(sent, do: :waiting, else: :inbox)

  defp transition(_, _), do: :review
end
