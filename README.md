# Siphonophore

A nonverbal cooperative deep-sea expedition for Godot 4.8. Players spawn in a **Central Sanctuary** around a giant carved stone socket, scout outward into dark organic reef caverns, manage **Light** as a living resource, **link together** into composite siphonophores, slot smaller relics into carved recesses to unlock shortcuts, and haul the **Grand Relic** home to the center.

### Roles (swappable inside the Central Sanctuary via `E`)
- **Surge** — *The muscle in the dark.* Strong push/pull and torque on relics, tight vision shroud, higher light burn when pushing.
- **Flare** — *The eyes of the deep.* Wide panoramic view of the cavern, weak push, bright golden caustic pings to guide Surges.
- **Siphon** — *The pulse that feeds.* Large light reservoir (2.6×), fast harvesting from light sources, streams stored light to nearby or linked teammates.

### Mechanics & Controls
- **WASD** — Swim and push relics (pushing off-center rotates them).
- **Space** — Tap to emit an organic caustic ping; hold to glow.
- **E** — Link/detach to a nearby relic or swimmer (forming living pulling ropes & power cables), or switch roles at a sanctuary shrine.
- **Backspace** — Bud back at the Central Sanctuary if dormant at 0% light.
- **Light Ecology** — Recharge at upper **Sunlit Shallows** (photosynthesis), midwater **Ostracod Blooms** (kleptoluminescence / boid swarms), or deep wall-rooted **Abyssal Vents** (chemosynthesis).

Open `project.godot` with Godot 4.8 and press F5 to play solo (`Tab` cycles roles in solo), or use the Co-op icon to connect to a live dedicated pond server.

[Dedicated server & Docker](SERVER.md) · [Turn one · Controls, builds and contributor notes](TURN-ONE.md) · [Local and LAN co-op](net/README.md) · [Future ideas](ideas/llm-map-generator.md)

---

### 1. The Siphonophore Choir

**Far country:** the deep sea. A siphonophore looks like one animal but is a colony of specialised zooids: swimmers, stingers, feeders, lights.

**Transposed:** the vine becomes **bioluminescence**, light the body makes whether or not it means to, the only speech in the dark. The bide becomes **holding formation** around a zooid that's flaring. The ward becomes **going dark**, which keeps you safe but means no one can find you.

**Pitch:** a cooperative game for 3–6 players, each a zooid of one long body. You can only communicate by light, and your light leaks. The colony survives by learning to read one another kindly.

**Seed question:** what does it cost a colony when one member refuses to glow?
