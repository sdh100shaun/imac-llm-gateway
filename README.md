# iMac LLM Gateway

A LiteLLM proxy on an iMac: local `qwen2.5-coder:7b` (native Ollama, Metal GPU) as the primary model, with Claude as the fallback. Responses are cached in Redis.

| Component | Where it runs | Port |
|---|---|---|
| Ollama | natively on macOS (Homebrew) | 11434 |
| LiteLLM proxy | Docker | 4000 |
| Redis cache | Docker (internal network only) | — |

## Setup

Requires Homebrew and Docker Desktop.

```bash
./setup.sh     # install Ollama, pull the model, create .env, start the stack
./start.sh     # start later
./stop.sh      # stop the containers (Ollama keeps running)
```

`setup.sh` creates `.env` from `.env.example`, asks for `ANTHROPIC_API_KEY`, and generates a random `LITELLM_MASTER_KEY`.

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

## Notes

- Port 4000 is published on all interfaces so other machines on the LAN can use the gateway; every request needs the master key. Change it to `127.0.0.1:4000:4000` in `docker-compose.yml` to keep it local.
- `max_budget` in `config.yaml` is only enforced if a Postgres `DATABASE_URL` is configured.
- The health check uses `/health/liveliness`. `/health` calls every model, Anthropic included, so it costs money.
