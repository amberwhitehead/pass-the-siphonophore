extends RefCounted
## Organic, curved multi-wing expedition cavern for Siphonophore.
## Built from sweeping coral ridges of varied thickness, anchored boulders, wall-attached flora,
## multi-layer parallax background reef & floating plankton, 3 ecological Light sources,
## 3 Role-Swap Shrines in the Central Sanctuary, 3 shaped relics, and 2 retractable gates.

const BOUNDS_MIN := Vector2(-2800.0, -1800.0)
const BOUNDS_MAX := Vector2(2800.0, 1800.0)
const HUB_POS := Vector2.ZERO
const HUB_RADIUS := 480.0


static func build(
	puzzle_id: int = 1,
	peak_players: int = 6,
	seed_value: int = 0,
	duration: float = 3600.0
) -> Dictionary:
	var eff_peak := clampi(peak_players, 1, 100)
	var actual_seed := seed_value if seed_value != 0 else (puzzle_id * 2654435761 + eff_peak * 97 + 4242)
	var rng := RandomNumberGenerator.new()
	rng.seed = actual_seed

	var grand_mass := 3.6
	var sub_mass := 2.2
	if eff_peak <= 4:
		grand_mass = 2.8 + eff_peak * 0.2
		sub_mass = 1.9
	elif eff_peak <= 9:
		grand_mass = 3.8 + (eff_peak - 4) * 0.42
		sub_mass = 2.3
	elif eff_peak <= 25:
		grand_mass = 6.2 + (eff_peak - 9) * 0.32
		sub_mass = 3.2
	else:
		grand_mass = 11.5 + (eff_peak - 25) * 0.22
		sub_mass = 4.4

	var wall_radius := 44.0
	var walls: Array = []

	# Sweeping organic reef ridges (no 90-degree straight lines!).
	# Each ridge is a curved chain of segments with varied thickness.
	# --- Central Sanctuary organic framing arcs ---
	_add_ridge(walls, [Vector2(-920, -1080), Vector2(-780, -720), Vector2(-740, -390)], [78.0, 56.0])
	_add_ridge(walls, [Vector2(-760, 390), Vector2(-830, 740), Vector2(-640, 1080)], [58.0, 76.0])
	_add_ridge(walls, [Vector2(780, -1120), Vector2(880, -710), Vector2(850, -360)], [74.0, 54.0])
	_add_ridge(walls, [Vector2(860, 360), Vector2(920, 690), Vector2(780, 1020)], [56.0, 72.0])

	# --- Gate 1: Curved East Direct Haul Shortcut (unlocked by west_key in slot_west) ---
	walls.append(_wall(Vector2(850, -330), Vector2(860, 330), 38.0, "gate_east_shortcut"))

	# --- West Wing (winding coral grotto around L-Key sub-puzzle) ---
	_add_ridge(walls, [Vector2(-1680, -1720), Vector2(-1520, -1160), Vector2(-1620, -560)], [84.0, 62.0])
	_add_ridge(walls, [Vector2(-1580, 290), Vector2(-1740, 640), Vector2(-2180, 780), Vector2(-2640, 520)], [64.0, 74.0, 82.0])
	_add_ridge(walls, [Vector2(-1520, -140), Vector2(-1280, -340), Vector2(-1080, -290)], [62.0, 48.0])

	# --- North Sunlit Shallows undulating ridge ---
	_add_ridge(walls, [Vector2(-560, -1060), Vector2(-120, -960), Vector2(360, -1050)], [68.0, 62.0])
	_add_ridge(walls, [Vector2(1340, -1760), Vector2(1460, -1340), Vector2(1380, -940)], [80.0, 58.0])

	# --- Deep East Grand Relic Cavern (curved choke requiring T-shape rotation!) ---
	_add_ridge(walls, [Vector2(1480, -760), Vector2(1590, -420), Vector2(1520, -130)], [72.0, 52.0])
	_add_ridge(walls, [Vector2(1540, 290), Vector2(1620, 620), Vector2(1480, 930)], [56.0, 74.0])
	_add_ridge(walls, [Vector2(2140, -1040), Vector2(2480, -820), Vector2(2760, -540)], [82.0, 88.0])
	_add_ridge(walls, [Vector2(2220, 820), Vector2(2520, 640), Vector2(2760, 460)], [80.0, 86.0])

	# --- Gate 2: Abyssal Vent Fuel Shortcut (unlocked by north_key in slot_vent) ---
	walls.append(_wall(Vector2(1180, 930), Vector2(1780, 910), 38.0, "gate_vent_shortcut"))

	# --- South Abyssal Trench curving walls ---
	_add_ridge(walls, [Vector2(-480, 1080), Vector2(40, 980), Vector2(560, 1090)], [74.0, 68.0])
	_add_ridge(walls, [Vector2(-1940, 1220), Vector2(-1520, 1140), Vector2(-1080, 1260)], [76.0, 66.0])

	# --- Organic perimeter cavern walls enclosing all 4 edges of the map ---
	_add_ridge(walls, [
		Vector2(-2760, -1720), Vector2(-2050, -1690), Vector2(-1320, -1760),
		Vector2(-540, -1710), Vector2(220, -1760), Vector2(980, -1710),
		Vector2(1820, -1750), Vector2(2760, -1710)
	], [92.0, 84.0, 96.0, 82.0, 90.0, 86.0, 94.0])
	_add_ridge(walls, [
		Vector2(-2760, 1710), Vector2(-2020, 1750), Vector2(-1480, 1660),
		Vector2(-740, 1740), Vector2(80, 1690), Vector2(860, 1750),
		Vector2(1660, 1650), Vector2(2260, 1740), Vector2(2760, 1700)
	], [94.0, 88.0, 92.0, 86.0, 90.0, 88.0, 94.0, 92.0])
	_add_ridge(walls, [
		Vector2(-2740, -1720), Vector2(-2710, -1040), Vector2(-2770, -340),
		Vector2(-2690, 380), Vector2(-2760, 1080), Vector2(-2740, 1710)
	], [92.0, 86.0, 94.0, 88.0, 92.0])
	_add_ridge(walls, [
		Vector2(2740, -1710), Vector2(2690, -1020), Vector2(2760, -300),
		Vector2(2700, 420), Vector2(2760, 1080), Vector2(2740, 1700)
	], [92.0, 86.0, 94.0, 88.0, 92.0])

	# --- Natural curving cavern corner outcrops (eliminates boxy map corners!) ---
	_add_ridge(walls, [Vector2(-2720, -1180), Vector2(-2420, -1480), Vector2(-1980, -1700)], [92.0, 88.0])
	_add_ridge(walls, [Vector2(-2720, 1180), Vector2(-2400, 1480), Vector2(-1960, 1700)], [92.0, 88.0])
	_add_ridge(walls, [Vector2(2040, -1700), Vector2(2460, -1440), Vector2(2720, -1120)], [90.0, 92.0])
	_add_ridge(walls, [Vector2(2020, 1700), Vector2(2440, 1440), Vector2(2720, 1120)], [90.0, 92.0])

	# Role-switching polyp shrines inside the Central Sanctuary (only usable in hub).
	var role_buds: Array = [
		{"role": "surge", "pos": Vector2(-290.0, -245.0), "radius": 66.0},
		{"role": "flare", "pos": Vector2(0.0, -340.0), "radius": 66.0},
		{"role": "siphon", "pos": Vector2(290.0, -245.0), "radius": 66.0},
	]

	# Three ecological Light recharge sources (Abyssal Vents rooted right on the south reef wall!):
	var light_sources: Array = [
		{"id": "sun_nw", "kind": "sunlight", "pos": Vector2(-1080.0, -1380.0), "radius": 440.0, "rate": 16.0},
		{"id": "sun_ne", "kind": "sunlight", "pos": Vector2(1020.0, -1360.0), "radius": 440.0, "rate": 16.0},
		{"id": "vent_sw", "kind": "vent", "pos": Vector2(-1480.0, 1560.0), "radius": 240.0, "rate": 32.0},
		{"id": "vent_se", "kind": "vent", "pos": Vector2(1660.0, 1550.0), "radius": 240.0, "rate": 32.0},
	]

	var blooms: Array = [
		_bloom(1, Vector2(-1200.0, -760.0)),
		_bloom(2, Vector2(-1980.0, 120.0)),
		_bloom(3, Vector2(-320.0, 720.0)),
		_bloom(4, Vector2(460.0, -680.0)),
		_bloom(5, Vector2(1220.0, -480.0)),
		_bloom(6, Vector2(1880.0, 560.0)),
	]

	var relics: Array = [
		_make_relic(
			"grand",
			true,
			Vector2(2140.0, 80.0),
			0.45,
			grand_mass,
			30.0,
			[
				Vector4(-56.0, -158.0, -56.0, 158.0),
				Vector4(-56.0, 0.0, 114.0, 0.0),
			]
		),
		_make_relic(
			"west_key",
			false,
			Vector2(-2120.0, -240.0),
			-0.35,
			sub_mass,
			26.0,
			[
				Vector4(-42.0, -96.0, -42.0, 76.0),
				Vector4(-42.0, 76.0, 84.0, 76.0),
			]
		),
		_make_relic(
			"north_key",
			false,
			Vector2(1860.0, -1180.0),
			0.8,
			sub_mass,
			25.0,
			[
				Vector4(-92.0, 0.0, 92.0, 0.0),
				Vector4(92.0, 0.0, 92.0, 68.0),
			]
		),
	]

	var slots: Array = [
		{
			"id": "slot_grand",
			"relic_id": "grand",
			"pos": HUB_POS,
			"angle": 0.0,
			"is_grand": true,
			"unlocks_gate": "",
			"hold": 0.0,
			"locked": false,
		},
		{
			"id": "slot_west",
			"relic_id": "west_key",
			"pos": Vector2(-1140.0, 440.0),
			"angle": PI * 0.5,
			"is_grand": false,
			"unlocks_gate": "gate_east_shortcut",
			"hold": 0.0,
			"locked": false,
		},
		{
			"id": "slot_vent",
			"relic_id": "north_key",
			"pos": Vector2(1180.0, 620.0),
			"angle": 0.0,
			"is_grand": false,
			"unlocks_gate": "gate_vent_shortcut",
			"hold": 0.0,
			"locked": false,
		},
	]

	var gates := {
		"gate_east_shortcut": {"open": false, "progress": 0.0},
		"gate_vent_shortcut": {"open": false, "progress": 0.0},
	}

	var flora := _build_wall_flora(rng, walls, light_sources)
	var bg_props := _build_parallax_reef(rng)
	var plankton_props := _build_parallax_plankton(rng)
	var grand_relic: Dictionary = relics[0]

	return {
		"id": puzzle_id,
		"seed": actual_seed,
		"peak_players": eff_peak,
		"duration": duration,
		"elapsed": 0.0,
		"solved": false,
		"solve_hold": 0.0,
		"solved_at": -1.0,
		"reset_timer": 0.0,
		"bounds_min": BOUNDS_MIN,
		"bounds_max": BOUNDS_MAX,
		"hub": {"pos": HUB_POS, "radius": HUB_RADIUS},
		"role_buds": role_buds,
		"wall_radius": wall_radius,
		"walls": walls,
		"gates": gates,
		"relics": relics,
		"slots": slots,
		"light_sources": light_sources,
		"blooms": blooms,
		"flora": flora,
		"bg_props": bg_props,
		"plankton_props": plankton_props,
		"goal": {"pos": HUB_POS, "radius": 185.0},
		"piece": grand_relic,
	}


static func _add_ridge(walls: Array, pts: Array[Vector2], radii: Array[float]) -> void:
	for i in range(pts.size() - 1):
		var r := radii[mini(i, radii.size() - 1)]
		walls.append(_wall(pts[i], pts[i + 1], r))


static func _wall(a: Vector2, b: Vector2, r: float = 44.0, gate: String = "") -> Dictionary:
	return {"a": a, "b": b, "r": r, "gate": gate}


static func _bloom(id: int, anchor: Vector2) -> Dictionary:
	return {
		"id": id,
		"anchor": anchor,
		"pos": anchor,
		"radius": 115.0,
		"charge": 1.0,
		"phase": float(id) * 1.37,
	}


static func _make_relic(
	id: String,
	is_grand: bool,
	pos: Vector2,
	angle: float,
	mass: float,
	cap_r: float,
	capsules: Array
) -> Dictionary:
	var inertia := 0.0
	var sample_count := 0
	for c: Vector4 in capsules:
		var a := Vector2(c.x, c.y)
		var b := Vector2(c.z, c.w)
		for i in 7:
			var pt := a.lerp(b, float(i) / 6.0)
			inertia += pt.length_squared() + 0.5 * cap_r * cap_r
			sample_count += 1
	inertia = maxf(inertia * (mass / float(maxi(1, sample_count))), mass * 6500.0)
	return {
		"id": id,
		"is_grand": is_grand,
		"pos": pos,
		"angle": angle,
		"vel": Vector2.ZERO,
		"ang_vel": 0.0,
		"mass": mass,
		"inertia": inertia,
		"radius": cap_r,
		"capsules": capsules,
		"locked": false,
		"push_energy": 0.0,
		"push_point": pos,
	}


static func _build_wall_flora(rng: RandomNumberGenerator, walls: Array, light_sources: Array) -> Array:
	var props: Array = []
	var kinds := ["sea_fan", "kelp", "anemone", "tube_sponge", "brain_coral", "feather_star"]

	# Lush, dense flora attached directly to both sides of permanent reef walls!
	for w: Dictionary in walls:
		if not String(w.gate).is_empty():
			continue
		var a: Vector2 = w.a
		var b: Vector2 = w.b
		var wr: float = float(w.get("r", 44.0))
		var seg := b - a
		var length := seg.length()
		var perp := Vector2(-seg.y, seg.x) / maxf(length, 1.0)
		var count := maxi(4, int(length / 82.0))
		for i in count:
			var t := (float(i) + rng.randf_range(0.08, 0.92)) / float(count)
			var side := -1.0 if (i % 2 == 0) else 1.0
			var normal := perp * side
			var kind: String = kinds[rng.randi() % kinds.size()]
			var sc := rng.randf_range(0.52, 1.42)
			var compact := kind in ["anemone", "brain_coral", "tube_sponge"]
			var root_ofs := normal * (wr * rng.randf_range(0.72, 0.94) + (12.0 * sc if compact else 28.0 * sc))
			var out_rot := -(normal.angle() + PI * 0.5) + rng.randf_range(-0.36, 0.36)
			props.append({
				"kind": kind,
				"pos": a.lerp(b, t) + root_ofs,
				"scale": sc,
				"rot": out_rot,
				"layer": 1,
				"phase": rng.randf_range(0.0, TAU),
			})
			# Occasional smaller companion polyp/coral nestled right beside it
			if rng.randf() < 0.42:
				var c_kind: String = kinds[rng.randi() % kinds.size()]
				var c_sc := rng.randf_range(0.38, 0.78)
				var tang := seg.normalized() * rng.randf_range(-34.0, 34.0)
				props.append({
					"kind": c_kind,
					"pos": a.lerp(b, t) + normal * (wr * 0.82 + 14.0 * c_sc) + tang,
					"scale": c_sc,
					"rot": out_rot + rng.randf_range(-0.45, 0.45),
					"layer": 1,
					"phase": rng.randf_range(0.0, TAU),
				})

	# Hydrothermal vent chimneys rooted directly into the southern reef wall, facing inward.
	for ls: Dictionary in light_sources:
		if ls.kind == "vent":
			props.append({
				"kind": "vent",
				"pos": ls.pos + Vector2(0.0, 32.0),
				"scale": 1.45,
				"rot": rng.randf_range(-0.18, 0.18),
				"layer": 1,
				"phase": rng.randf_range(0.0, TAU),
			})
	return props


static func _build_parallax_reef(rng: RandomNumberGenerator) -> Array:
	# Deep abyssal background reef shelves ONLY (strict split: anemones/sea_fans/kelp stay on walls!).
	var props: Array = []
	for i in 56:
		var depth_layer := 0 if i < 32 else 1
		props.append({
			"kind": "reef_shelf",
			"pos": Vector2(rng.randf_range(-2650.0, 2650.0), rng.randf_range(-1680.0, 1680.0)),
			"scale": rng.randf_range(1.7, 3.2) if depth_layer == 0 else rng.randf_range(1.0, 2.0),
			"rot": rng.randf_range(0.0, TAU),
			"parallax": 0.48 if depth_layer == 0 else 0.72,
			"dim": 0.28 if depth_layer == 0 else 0.46,
			"phase": rng.randf_range(0.0, TAU),
		})
	return props


static func _build_parallax_plankton(rng: RandomNumberGenerator) -> Array:
	# Modular drifting microscopic plankton across mid-deep and near-foreground parallax layers.
	var props: Array = []
	for i in 64:
		var near := i >= 44
		props.append({
			"pos": Vector2(rng.randf_range(-2750.0, 2750.0), rng.randf_range(-1750.0, 1750.0)),
			"scale": rng.randf_range(0.28, 0.72) if not near else rng.randf_range(0.55, 1.05),
			"rot": rng.randf_range(0.0, TAU),
			"spin": rng.randf_range(-0.18, 0.18),
			"drift": Vector2(rng.randf_range(-14.0, 14.0), rng.randf_range(-9.0, 9.0)),
			"parallax": 1.12 if near else 0.88,
			"dim": 0.42 if near else 0.58,
			"phase": rng.randf_range(0.0, TAU),
		})
	return props
