FROM elixir:1.18 AS build
WORKDIR /app
RUN mix local.hex --force && mix local.rebar --force
COPY mix.exs mix.lock ./
RUN mix deps.get --check-locked && mix deps.compile && MIX_ENV=test mix deps.compile

FROM elixir:1.18-slim
WORKDIR /app
COPY --from=build /etc/ssl/certs/ca-certificates.crt /etc/ssl/certs/ca-certificates.crt
RUN useradd -m -u 10001 inbox && chown inbox /app && \
    install -d -m 700 -o inbox /home/inbox/.config/agent-mail
COPY --from=build --chown=inbox /root/.mix /home/inbox/.mix
COPY --from=build --chown=inbox /app/ ./
COPY --chown=inbox . .
USER inbox
ENV HOME=/home/inbox
RUN mix compile --warnings-as-errors && MIX_ENV=test mix compile --warnings-as-errors
CMD ["bin/agent-mail", "demo"]
