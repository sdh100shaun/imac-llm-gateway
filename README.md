# iMac LLM Gateway

A LiteLLM proxy on an iMac: local `qwen2.5-coder:7b` (Ollama) as the primary model, with Claude as the fallback. Responses are cached in Redis, and spend is tracked in Postgres with per-key budgets.

| Component | Where it runs | Port |
|---|---|---|
| Ollama | natively on macOS (Homebrew) | 11434 |
| LiteLLM proxy | Docker | 4000 |
| Redis cache | Docker (internal network only) | — |
| Postgres (spend, keys, budgets) | Docker (internal network only) | — |

## Setup

Requires Homebrew and Docker Desktop.

```bash
./setup.sh     # install Ollama, pull the model, create .env, start the stack
./start.sh     # start later
./stop.sh      # stop the containers (Ollama keeps running)
```

`setup.sh` creates `.env` from `.env.example`, asks for `ANTHROPIC_API_KEY`, and generates `LITELLM_MASTER_KEY`, `POSTGRES_PASSWORD` and `UI_PASSWORD`.

## Models

| Name to request | Backend |
|---|---|
| `qwen-coder` | `ollama_chat/qwen2.5-coder:7b`, 16k context |
| `claude-fallback` | `anthropic/claude-opus-5-5` |

Requests to `qwen-coder` move to `claude-fallback` on errors, timeouts (180 s) or prompts too long for the context window.

```bash
curl http://localhost:4000/chat/completions \
  -H "Authorization: Bearer $LITELLM_MASTER_KEY" \
  -H "Content-Type: application/json" \
  -d '{"model":"qwen-coder","messages":[{"role":"user","content":"Write a Python hello world"}]}'
```

## Budgets and keys

Use the master key only for admin. Give each client or device its own key, with its own monthly budget:

```bash
./scripts/new-key.sh macbook 50                  # $50 per 30 days, warning at 80%
./scripts/new-key.sh devcontainer 10 qwen-coder  # local model only: can never spend on Claude
./scripts/spend.sh                               # total and per-key spend
./scripts/backup-db.sh                           # dump spend data to backups/ (schedule daily)
```

- Each key is shown once. Keep it in the device's password manager or environment, never in git.
- A key over its budget gets a `budget_exceeded` error. The whole gateway also has a cap (`max_budget` in `config.yaml`, $100 per 30 days by default).
- Local models are priced at $0, so spend shows Claude use only.
- Spend logs hold cost and token counts, not prompts or responses.
- Dashboard: `http://localhost:4000/ui`, login `UI_USERNAME` / `UI_PASSWORD` from `.env`.
- As a backstop, also set a monthly spend limit on the Anthropic API key in the Claude Console.
- The LiteLLM image is pinned. To upgrade, change the tag in `docker-compose.yml`, run `./scripts/backup-db.sh`, then `./start.sh`.

## Notes

- Port 4000 is published on all interfaces so other machines on the LAN can use the gateway; every request needs the master key. Change it to `127.0.0.1:4000:4000` in `docker-compose.yml` to keep it local.
- The health check uses `/health/liveliness`. `/health` calls every model, Anthropic included, so it costs money.
