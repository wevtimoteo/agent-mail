defmodule AgentMail.Policy do
  @moduledoc "Validate the receiving address and filter mail before persistence and on every read."

  def address(value) when is_binary(value) do
    case Regex.run(~r/\A([a-zA-Z0-9.!#$%&'+=?^_~-]+)@([a-zA-Z0-9.-]+)\z/, value) do
      [_, local, domain] -> local <> "@" <> String.downcase(domain)
      _ -> nil
    end
  end

  def address(_), do: nil

  def permissions(json, account) do
    # JSON.decode! would discard duplicate keys before validation.
    {map, _, rest} =
      :json.decode(json, %{}, %{
        object_start: fn _ -> %{} end,
        object_finish: fn result, outer -> {result, outer} end,
        object_push: fn k, v, acc ->
          key = address(k)

          unless key && is_list(v) && Enum.all?(v, &address/1) && not Map.has_key?(acc, key),
            do: raise(ArgumentError)

          Map.put(acc, key, MapSet.new(v, &address/1))
        end
      })

    true = String.trim(rest) == ""
    Map.get(map, account, MapSet.new())
  rescue
    _ -> MapSet.new()
  end

  def filter(rows, account, allowed) do
    rows
    |> Enum.filter(&String.contains?(&1["subject"], "[PeerDecision]"))
    |> Enum.map(&classify(&1, account, allowed))
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq_by(&{&1["messageId"], &1["peer"], &1["sent"]})
    |> Enum.sort_by(& &1["date"])
  end

  defp classify(row, account, allowed) do
    from = address(row["from"])
    to = address(row["to"])
    sent = row["sent"] == true

    cond do
      row["unsafe"] || row["messageId"] in [nil, ""] ->
        dead(row)

      sent and (from != account or to not in allowed) ->
        nil

      not sent and (to != account or from not in allowed) ->
        dead(row)

      true ->
        row
        |> Map.take(~w(messageId from date subject body))
        |> Map.merge(%{"peer" => if(sent, do: to, else: from), "sent" => sent})
    end
  end

  def visible(rows, allowed) do
    Enum.flat_map(rows, fn row ->
      cond do
        row["dead"] || row["peer"] in allowed -> [row]
        row["sent"] -> []
        true -> [dead(row)]
      end
    end)
  end

  defp dead(row), do: row |> Map.take(~w(messageId date from)) |> Map.put("dead", true)
end
