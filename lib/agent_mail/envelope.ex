defmodule AgentMail.Envelope do
  @moduledoc "Shared, conservative header validation for Apple Mail and IMAP."
  alias AgentMail.Policy
  alias Mail.Parsers.RFC2822

  def apple(item) do
    parse(item["headers"], item["sent"], item["date"], to_string(item["id"]), fn ->
      item["body"]
    end)
  end

  def imap(raw, sent, date, fallback) do
    [headers | _] = :binary.split(raw, "\r\n\r\n")

    parse(headers, sent, date, fallback, fn ->
      if byte_size(raw) >= 262_144 do
        ""
      else
        RFC2822.parse(raw, charset_handler: &charset/2) |> plain() || ""
      end
    end)
  end

  defp parse(headers, sent, date, fallback, read_body) do
    true = String.valid?(headers)

    fields =
      headers
      |> String.replace(~r/\r?\n[ \t]+/, " ")
      |> String.split(~r/\r?\n/, trim: true)
      |> Enum.map(fn line ->
        [key, value] = String.split(line, ":", parts: 2)
        {String.downcase(String.trim(key)), String.trim(value)}
      end)
      |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))

    [sender] = fields["from"]
    [recipient] = fields["to"]
    [id] = fields["message-id"]
    [encoded] = fields["subject"]

    {"subject", subject} =
      RFC2822.parse_header("Subject: " <> encoded, charset_handler: &charset/2)

    true = String.valid?(subject)
    from = mailbox(sender)
    to = mailbox(recipient)

    reply_ok =
      case fields["reply-to"] do
        nil -> true
        [value] -> mailbox(value) == from
        _ -> false
      end

    unsafe =
      is_nil(from) or is_nil(to) or id == "" or not reply_ok or
        Map.has_key?(fields, "cc") or
        Enum.any?(fields["authentication-results"] || [], &failed?/1)

    body = if unsafe, do: "", else: read_body.()
    true = String.valid?(body)

    %{
      "messageId" => id,
      "date" => date,
      "from" => from || "",
      "to" => to || "",
      "subject" => subject,
      "sent" => sent,
      "unsafe" => unsafe,
      "body" => String.slice(body, 0, 65536)
    }
  rescue
    _ ->
      %{
        "messageId" => fallback,
        "date" => date,
        "from" => "",
        "unsafe" => true,
        "subject" => "[PeerDecision]",
        "sent" => sent
      }
  end

  defp mailbox(value) do
    case Regex.run(~r/\A(?:[^<>,@"]*|"[^"]*")\s*<([^<>]+)>\z/, value) do
      [_, addr] -> Policy.address(addr)
      _ -> Policy.address(value)
    end
  end

  defp failed?(header) do
    clean =
      Enum.reduce_while(1..12, header, fn _, line ->
        if String.contains?(line, "("),
          do: {:cont, String.replace(line, ~r/\([^()]*\)/, " ")},
          else: {:halt, line}
      end)

    String.contains?(clean, "(") or
      Regex.match?(~r/\b(?:dmarc|dkim|spf)\s*(?:\/\s*\d+\s*)?=\s*fail\b/i, clean)
  end

  defp plain(%{headers: %{"content-disposition" => ["attachment" | _]}}), do: nil
  defp plain(%{multipart: true, parts: parts}), do: Enum.find_value(parts, &plain/1)

  defp plain(%{headers: headers, body: body}) do
    case headers["content-type"] do
      nil -> body
      ["text/plain" | _] -> body
      _ -> nil
    end
  end

  defp charset(name, body) do
    case String.downcase(name) do
      name when name in ["utf-8", "utf8", "us-ascii", "ascii"] -> body
      name when name in ["iso-8859-1", "latin1"] -> :unicode.characters_to_binary(body, :latin1)
      _ -> raise ArgumentError
    end
  end
end
