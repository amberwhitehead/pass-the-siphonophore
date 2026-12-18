# Dedicated Cooperative Pond Server

Siphonophore includes a headless Godot dedicated server (`net/server.gd`) that runs a persistent shared T-shape cooperative puzzle pond, assigns balanced **Surge** and **Flare** roles, adapts puzzle size/mass to rolling peak player counts, and records JSONL replays for end-of-puzzle timelapse videos.

## Run locally

```sh
godot --headless --script res://net/server.gd -- --port=9080 --bind=127.0.0.1 --data=/tmp/siphonophore-data --duration=3600
```

Options (also configurable via environment variables):

| Flag | Env var | Default | Purpose |
|---|---|---|---|
| `--port=N` | `PORT` | `9080` | WebSocket listen port |
| `--bind=ADDR` | `BIND_ADDRESS` | `0.0.0.0` | Listen interface |
| `--data=DIR` | `DATA_DIR` | *(memory only)* | Directory for `state.json` and `replays/*.jsonl` |
| `--duration=SEC` | `PUZZLE_DURATION` | `3600` | Seconds before an unsolved puzzle rotates |
| `--peak=N` | `DEFAULT_PEAK` | `6` | Initial target player count (5–7 players) |
| `--render-replays` | `RENDER_REPLAYS=1` | off | Auto-render `.mp4` timelapse when a puzzle ends |

Open the game (desktop or web), click the **Co-op** button, and choose **Join live pond**. On web deployments served behind HTTPS, the client automatically connects to `wss://<host>/ws` (falling back to solo puzzle mode if unreachable).

## Render a timelapse manually

```sh
python3 tools/render_replay.py /data/replays/puzzle_0001.jsonl --out puzzle_0001.mp4
```

Requires `pillow` and `ffmpeg` (both are preinstalled in `Dockerfile`).

## Deploy with Docker / Fly.io

Two generic Dockerfiles live in this repo (keep provider-specific `fly.*.toml` configs in your deployment repo):

- [Dockerfile.server](Dockerfile.server) — headless Godot pond server with Python, Pillow, and `ffmpeg` for automatic replay rendering (listens on `9080`, persists to `/data`).
- [Dockerfile.web](Dockerfile.web) — `nginx` static host for `build/web/` (listens on `8080`), lazily proxying `/ws` to `$BACKEND_HOST` (default `pass-the-siphonophore-server.internal:9080` over Fly's 6PN network) so web clients auto-connect via `wss://<your-host>/ws`.
