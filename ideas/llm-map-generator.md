# Idea: Sandboxed LLM Agent Map Builder

## Overview
Instead of relying solely on fixed procedural templates when rotating to a new daily or weekly puzzle period, the server can spawn a **sandboxed coding/design agent** (e.g., Claude Code, Codex, or Pi) equipped with a small, deterministic set of map-authoring and verification tools to design a brand-new multi-puzzle ocean cavern.

## Why an Agent Instead of Pure Procedural Generation?
- **Intentional pacing & spatial storytelling:** An agent can design memorable landmarks—a sunlit kelp atrium, a deceptive narrow choke that rewards a linked tug-of-war, a hidden vent shortcut unlocked by a side-wing L-key—rather than uniform random baffles.
- **Adaptive design from live telemetry:** Before building the next map, the agent can read a compact summary of the previous period (peak player count, role distribution, solve duration, where players got stuck in the replay) and tailor the next world accordingly.
- **Solvability guaranteed by tools:** The agent never ships an unverified layout—it must pass an automated headless Godot physics/clearance check before publishing.

## Proposed Toolset for the Sandboxed Agent
Run the agent in a locked-down container with **no network access** and **no access to game source code**, exposing only a structured map workspace and CLI tools:

1. `map_init(width, height, hub_pos)` — initializes a blank JSON map schema.
2. `add_chamber(name, center, radius)` / `add_reef_wall(ax, ay, bx, by, radius, gate_id="")` — carves caverns, reef ridges, and retractable gate barriers.
3. `add_relic(id, shape_capsules, radius, start_pos, mass, is_grand)` — places movable shaped relics.
4. `add_slot(id, relic_id, pos, angle, unlocks_gate_id="")` — places carved stone recesses matching a relic's exact shape.
5. `add_light_source(kind, pos, radius)` — places `sunlight`, `ostracod_bloom`, or `abyssal_vent` recharge zones.
6. `add_flora(sprite, pos, scale, layer)` — decorates corridors and landmarks with modular flora props.
7. `verify_map(map.json)` — runs a headless Godot verification script that checks:
   - Hub, relics, slots, and light sources have zero illegal rock overlaps.
   - Every relic has a valid clearance path (with rotation) from its spawn to its carved stone slot once prerequisite gates open.
   - Light budget between recharge zones is traversable for Surges and Flares.
   - Renders a top-down preview PNG so a multimodal agent can visually inspect its own map and refine bottlenecks!

## Lifecycle Integration
1. Halfway through the current puzzle period (or upon solve), the server launches the sandboxed agent asynchronously to author `next_map.json`.
2. Only after `verify_map(next_map.json)` exits `0` does the server stage `next_map.json` for the next puzzle rotation.
3. If the agent fails or times out, the server falls back seamlessly to the deterministic generator / hand-crafted map pool.
