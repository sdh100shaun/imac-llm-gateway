# iMac LLM Gateway

A LiteLLM gateway on an always-on iMac, in front of local coding models served by Ollama on Apple-silicon Macs on the LAN, with Claude as the last resort. Responses are cached in Redis, and spend is tracked in Postgres with per-key budgets.

```
client ──key──▶ gateway (LiteLLM :4000, Redis, Postgres, ollama-proxy)
                  1. coder-large     → main Ollama Mac        qwen3-coder:30b
                  2. coder-small     → always-on Ollama Mac   qwen2.5-coder:7b
                  3. claude-fallback → Anthropic API (the only part that costs money)
```

| Component | Where it runs | Port |
|---|---|---|
| LiteLLM proxy | Gateway, Docker | 4000 |
| ollama-proxy (HAProxy) | Gateway, Docker (internal network only) | — |
| Redis cache | Gateway, Docker (internal network only) | — |
| Postgres (spend, keys, budgets) | Gateway, Docker (internal network only) | — |
| Ollama | Each Apple-silicon model Mac, native (login service) | 11434 |

The gateway itself runs no models, so it can be an Intel Mac. Ollama on Intel Macs uses only the CPU, which is too slow to be worth it.

## Setup

### 1. Each model Mac (Apple silicon)

Clone this repository on the Mac and run, depending on its role:

```bash
./scripts/setup-ollama-node.sh large   # main model, qwen3-coder:30b (~19 GB; needs ~32 GB+ of memory)
./scripts/setup-ollama-node.sh small   # always-on model, qwen2.5-coder:7b (~4.7 GB; fits an 8 GB Mac)
```

It installs Ollama with Homebrew and runs it as a login service. The service listens on the LAN, keeps one model and one request in memory at a time, and stores context at 8-bit (half the memory). Then it pulls the model and prints the address to give the gateway. Give each model Mac a fixed IP with a DHCP reservation on your router.

### 2. The gateway

Requires Docker Desktop.

```bash
./setup.sh     # create .env (asks for the two Ollama Macs' addresses), start the stack
./start.sh     # start later
./stop.sh      # stop the containers (spend data is kept)
```

`setup.sh` asks for `ANTHROPIC_API_KEY` and the addresses `OLLAMA_LARGE_ADDR` and `OLLAMA_SMALL_ADDR` (host:port). It generates `LITELLM_MASTER_KEY`, `POSTGRES_PASSWORD` and `UI_PASSWORD`.

**Moving from the old single-machine setup** (Ollama on the gateway itself): stop it with `brew services stop ollama`, pull this version, and run `./setup.sh`. It keeps your existing `.env` values and asks only for what's missing.

## Models and routing

| Name to request | Goes to | Context |
|---|---|---|
| `coder-large` | main Ollama Mac, `qwen3-coder:30b` | 16k tokens |
| `coder-small` | always-on Ollama Mac, `qwen2.5-coder:7b` | 8k tokens |
| `claude-fallback` | `anthropic/claude-opus-5-5` | 1M tokens |
| `qwen-coder` | alias of `coder-large`, for older clients | |

- **When a Mac is unavailable** (asleep, away, Ollama stopped): `coder-large` falls back to `coder-small`, then to `claude-fallback`.
- **When a prompt is too long for a local model's context:** it skips straight to a model that can take it. The check happens before the call, because Ollama would otherwise silently cut off the prompt.
- **When a Mac goes to sleep:** the gateway's `ollama-proxy` notices within about 20 seconds. Until then, a request to it waits about 4 seconds before falling back. After that, fallback is immediate. When the Mac wakes, it's used again within about 10 seconds.
- **Checks don't load models:** `ollama-proxy` checks each Mac with `GET /api/version`, which doesn't load a model, so it doesn't hold memory on the Mac.
- **The laptop as main Mac:** if your main model Mac is a laptop you also work on, it serves `coder-large` while it's awake on your network. The model is unloaded 10 minutes after its last use to give the memory back.

```bash
curl http://localhost:4000/chat/completions \
  -H "Authorization: Bearer $KEY" \
  -H "Content-Type: application/json" \
  -d '{"model":"coder-large","messages":[{"role":"user","content":"Write a Python hello world"}]}'
```

To see which Ollama Macs the gateway can reach: `docker compose logs ollama-proxy | grep -E 'UP|DOWN'`.

## Budgets and keys

Use the master key only for admin. Give each client or device its own key, with its own monthly budget:

```bash
./scripts/new-key.sh laptop 50                                 # $50 per 30 days, warning at 80%
./scripts/new-key.sh devcontainer 10 coder-large,coder-small  # local models only: never spends on Claude
./scripts/spend.sh                                            # total and per-key spend
./scripts/backup-db.sh                                        # dump spend data to backups/ (schedule daily)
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

### Restricting access to the Ollama Macs

Ollama has no authentication, so on each model Mac allow only the gateway to reach port 11434. With macOS's packet filter (replace `GATEWAY_IP`):

```bash
printf 'pass in quick on lo0 proto tcp to any port 11434\npass in quick proto tcp from GATEWAY_IP to any port 11434\nblock drop in quick proto tcp to any port 11434\n' \
  | sudo pfctl -a com.apple/llm-gateway -f -
sudo pfctl -E
```

Check it from another machine (connection should fail) and from the gateway (`./start.sh`, then the `ollama-proxy` log shows the Mac as UP). These rules don't survive a restart: re-run them after rebooting, or block port 11434 from other devices on your router if it supports that.
