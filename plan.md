# Siphonophore · Next Pass Plan

## Vision
Transform Siphonophore into a large-map, nonverbal cooperative deep-sea expedition where players start in a **Central Sanctuary**, scout outward into dark reef wings, manage **Light** as a living ecological resource, **link together** into composite siphonophores, slot smaller relics into carved stone recesses to open passages/shortcuts, and ultimately haul the **Grand Relic** back into the giant carved socket at the center of the map.

---

## 1. Future Ideas Doc (`ideas/llm-map-generator.md`)
Document the future concept of running a sandboxed coding agent (Claude Code / Codex / Pi) with custom map-authoring and solvability-verification tools to generate fresh multi-puzzle worlds for each puzzle period.

---

## 2. Modular, Layered, Animated Flora & Reef Graphics
Replace the single map-sized baked background textures (`abyss.webp` / `plankton.webp`) for the larger world with individual transparent prop sprites so maps can scale to any size and feel alive:
- **Individual transparent sprite assets** (generated via image generation + alpha cleanup to match the existing deep-sea bioluminescent palette):
  - Sea-feather / gorgonian coral fans
  - Deep-sea kelp / frond clusters
  - Bioluminescent anemone / polyp clusters
  - Hydrothermal abyssal vent chimneys
  - Sunlit shallow kelp / caustic flora
- **Multi-layer parallax & reactive sway shader (`art/flora.gdshader` + `art/flora_layer.gd`):**
  - Placed across background, mid, and foreground depth planes with individual phase/amplitude water sway.
  - **Client-side swimmer reactivity:** Props gently bend away and shimmer slightly when nearby players glide past (zero extra network traffic).

---

## 3. Single Large Hand-Crafted Central-Hub Map (`sim/world_map.gd` + `sim/puzzle.gd`)
Expand the playable pond to a rich multi-wing expedition map (e.g. `~7200 × 4400` world units) built around a **Central Starting Sanctuary**:
- **Central Sanctuary (Hub at `(0, 0)`):**
  - Spawn area for all players, illuminated gently so everyone can orient immediately.
  - Houses the **Grand Carved Stone Socket** (matching the Grand Relic's shape) — visible from frame 1 so the server-wide win condition is unmistakable without text.
  - Houses **3 Role-Swap Buds** (Thruster / Flare / Siphon) — players can switch roles **only** while inside the starting sanctuary.
- **Outer Wings & Sub-Puzzles:**
  - **Sub-Relic 1 (e.g., L-Key Relic in West Wing):** Slots into a carved stone recess to open a **sealed reef gate / direct haul corridor** back to the Central Sanctuary.
  - **Sub-Relic 2 (e.g., Bar/Y-Key Relic in South-West/North-East Wing):** Slots into a carved stone recess to unlock a **shortcut to an Abyssal Vent** and open a bypass around a tight reef choke.
  - **Grand Relic (Large T-Shape in Deep East/South Wing):** Heavy, multi-capsule relic hidden deep in the reef; must be navigated through chokes/bends (using opened shortcuts + linked pulling) and aligned into the **Central Sanctuary's Grand Socket** to win the puzzle period.
- **Carved Stone Slots & Gate Retraction (`art/slot.gdshader` + `sim/puzzle.gd`):**
  - Replace circular goal rings with **shape-matching carved stone recesses** using the exact same capsule SDF as each relic.
  - Docking requires matching **both position and orientation** (within a smooth tolerance) and holding briefly as the socket illuminates and clicks home.
  - Slotted sub-relics lock in place and smoothly retract/dissolve their linked reef gate wall(s).

---

## 4. Light as a Living Ecological Resource + 3 Roles
All players share a **Light (`0.0..max_light`)** resource inspired by real marine biology:
- **Three ecological recharge zones** (all replenishing the same Light resource):
  1. **Sunlit Shallows (Photosynthesis, upper map):** Gentle, steady passive recharge in sunlit shafts.
  2. **Midwater Ostracod Blooms (Kleptoluminescence / Diet, mid-map):** Drifting swarms of glowing micro-crustaceans eaten on contact for burst light; regenerate over time.
  3. **Abyssal Vents (Chemosynthesis, deep caverns):** High-output hydrothermal vents tucked in side pockets off the main haul routes.
- **Light drain & dormancy:**
  - Swimming, pushing hard, and pinging drain light (scaled by role).
  - Below ~25% light: thrust weakens and Thruster vision shrinks further.
  - At **0% light**: player enters a **dormant/drifting** state (very slow crawl, dim vision, faint distress flicker) until recharged by a Siphon/teammate — with an optional "Return to Sanctuary" key if stranded alone.
- **3 Balanced Roles** (auto-balanced on join; swappable in the Central Hub):
  - **Thruster:** Strong push/pull force & torque, tight vision shroud, highest light burn when exerting force.
  - **Flare:** Wide panoramic view, weak push, bright long-range golden pings (visible as edge beacons to Thrusters) to scout wings, relics, and light sources.
  - **Siphon (Gastrozooid):** 2.5–3× light capacity, rapid harvesting from blooms/vents/shafts, and streams stored light into nearby teammates (automatically or via `Space` / linking).

---

## 5. Universal Player & Relic Linking (Composite Siphonophores)
A general 1-button ability (`E` or click nearby) available to **all roles**:
- **Player-to-Player & Player-to-Relic Latching:**
  - Any swimmer can dock onto another player's tail or latch onto a relic's surface to form living chains/ropes; press `E` again (or pull past break threshold) to detach.
  - Powered by the existing XPBD distance-constraint solver in [sim/swim.gd](file:///home/dzejkop/pass-the-siphonophore/sim/swim.gd) and fused optically into one continuous liquid membrane by [art/cells.gd](file:///home/dzejkop/pass-the-siphonophore/art/cells.gd) + [art/life.gdshader](file:///home/dzejkop/pass-the-siphonophore/art/life.gdshader).
- **Emergent Cooperative Uses:**
  - **Living Ropes:** Latch onto a relic and chain Thrusters behind to **pull and pivot** relics around tight bends or across chokepoints.
  - **Living Power Cables:** Light automatically equalizes/flows along linked bodies (e.g., a Siphon parked on a vent streaming light down a chain of players into Thrusters hauling in the dark).

---

## 6. Networking, Persistence & Replay Updates
- Extend [net/pond_server.gd](file:///home/dzejkop/pass-the-siphonophore/net/pond_server.gd) and [net/session.gd](file:///home/dzejkop/pass-the-siphonophore/net/session.gd) snapshots to sync:
  - Multiple relics, carved stone slots, gate open states, light sources/ostracod blooms, player light levels, dormancy state, role-swap events, and player/relic link graphs.
- Update [net/replay_recorder.gd](file:///home/dzejkop/pass-the-siphonophore/net/replay_recorder.gd) and [tools/render_replay.py](file:///home/dzejkop/pass-the-siphonophore/tools/render_replay.py) to render the larger multi-wing map, carved slots, opening gates, light streams, and linked siphonophore chains in end-of-puzzle timelapses.

---

## 7. Verification Plan
- Keep all existing Turn 1 + Turn 2 headless Godot tests passing (`test_pond`, `test_swim`, `test_keys`, `test_cytosol`, `net/smoke`, `test_puzzle`, `test_server`).
- Add automated tests for:
  - Shape-matching slot alignment (position + angle) and gate unlocking.
  - Light drain, dormancy, recharge across all 3 ecological sources, and Siphon transfer.
  - Hub-only role switching.
  - Player-to-player and player-to-relic linking (rope pulling + light flow down a chain).
- Verify headless boot with zero script/shader errors, Web export build, and timelapse MP4 rendering.
