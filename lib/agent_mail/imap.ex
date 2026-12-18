defmodule AgentMail.IMAP do
  @moduledoc "Read-only IMAP over TLS. Use one short-lived connection per scan or idle period."
  alias AgentMail.Envelope
  @timeout 30_000

  def session(account, fun) do
    host = String.to_charlist(System.fetch_env!("AGENT_MAIL_IMAP_HOST"))

    {:ok, socket} =
      :ssl.connect(
        host,
        993,
        [
          :binary,
          active: false,
          packet: :line,
          packet_size: 1_048_576,
          verify: :verify_peer,
          cacerts: :public_key.cacerts_get(),
          server_name_indication: host,
          customize_hostname_check: [
            match_fun: :public_key.pkix_verify_hostname_match_fun(:https)
          ]
        ],
        @timeout
      )

    try do
      conn = {__MODULE__, socket}
      "* OK" <> _ = line(conn)
      authenticate(conn, System.get_env("AGENT_MAIL_IMAP_USER", account))
      fun.(conn)
    after
      :ssl.close(socket)
    end
  end

  def send_line(socket, cmd), do: :ssl.send(socket, [cmd, "\r\n"])
  def read_line(socket, timeout), do: :ssl.recv(socket, 0, timeout)

  def literal(socket, size) do
    :ok = :ssl.setopts(socket, packet: :raw)
    {:ok, data} = :ssl.recv(socket, size, @timeout)
    :ok = :ssl.setopts(socket, packet: :line)
    data
  end

  defp write({io, socket}, cmd), do: :ok = io.send_line(socket, cmd)

  defp line({io, socket}) do
    {:ok, data} = io.read_line(socket, @timeout)
    String.trim_trailing(data, "\r\n")
  end

  defp quoted(value) do
    false = String.contains?(value, ["\r", "\n", <<0>>])
    "\"" <> (value |> String.replace("\\", "\\\\") |> String.replace("\"", "\\\"")) <> "\""
  end

  defp authenticate(conn, user) do
    case System.get_env("AGENT_MAIL_IMAP_TOKEN") do
      nil ->
        secret = System.fetch_env!("AGENT_MAIL_IMAP_PASSWORD")
        command(conn, "LOGIN " <> quoted(user) <> " " <> quoted(secret))

      token ->
        write(conn, "A AUTHENTICATE XOAUTH2")
        "+" <> _ = line(conn)
        write(conn, Base.encode64("user=#{user}\x01auth=Bearer #{token}\x01\x01"))
        replies(conn, [])
    end
  end

  defp command(conn, cmd) do
    write(conn, "A " <> cmd)
    replies(conn, [])
  end

  defp replies({io, socket} = conn, acc) do
    case line(conn) do
      "A OK" <> _ ->
        Enum.reverse(acc)

      "* BYE" <> _ ->
        raise "Server disconnected"

      "* " <> data ->
        case Regex.run(~r/\{(\d+)\}\z/, data) do
          nil ->
            replies(conn, [data | acc])

          [_, n] ->
            size = String.to_integer(n)
            true = size in 1..262_144
            raw = io.literal(socket, size)
            tail = line(conn)
            true = String.ends_with?(tail, ")")
            replies(conn, [{data <> tail, raw} | acc])
        end

      _ ->
        raise "IMAP command failed"
    end
  end

  def fetch(conn, folders) do
    Enum.flat_map(folders, fn {folder, kind} ->
      command(conn, "EXAMINE " <> quoted(folder))

      command(conn, ~s(UID SEARCH SUBJECT "[PeerDecision]"))
      |> Enum.flat_map(fn
        "SEARCH" <> ids -> String.split(ids)
        _ -> []
      end)
      |> Enum.map(fn uid ->
        true = Regex.match?(~r/^\d+$/, uid)

        {meta, raw} =
          command(conn, "UID FETCH #{uid} (INTERNALDATE BODY.PEEK[]<0.262144>)")
          |> Enum.find(&is_tuple/1)

        [_, date] = Regex.run(~r/INTERNALDATE "([^"]+)"/i, meta)

        timestamp =
          date
          |> String.trim()
          |> String.replace("-", " ", global: false)
          |> String.replace("-", " ", global: false)
          |> Mail.Parsers.RFC2822.to_datetime()
          |> DateTime.to_iso8601()

        Envelope.imap(raw, kind == "sent", timestamp, folder <> ":" <> uid)
      end)
    end)
  end

  def idle({io, socket} = conn, folders) do
    supported =
      command(conn, "CAPABILITY") |> Enum.any?(fn line -> "IDLE" in String.split(line) end)

    if supported do
      {folder, _} = Enum.find(folders, fn {_, kind} -> kind == "received" end)
      command(conn, "EXAMINE " <> quoted(folder))
      write(conn, "A IDLE")
      "+" <> _ = line(conn)
      event = io.read_line(socket, 60_000)
      write(conn, "DONE")
      replies(conn, [])
      event == {:error, :timeout} or match?({:ok, _}, event)
    else
      false
    end
  end
end
