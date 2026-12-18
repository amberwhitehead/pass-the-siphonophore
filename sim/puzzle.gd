extends RefCounted
## Cooperative multi-wing puzzle simulation:
## - Multiple capsule-shaped relics with 2D rigid-body push, pull, and torque
## - Shape-matching carved stone slots (position + angle) that unlock reef gates & win
## - 3 ecological Light sources (Sunlit Shallows, Ostracod Blooms, Abyssal Vents)
## - 3 balanced roles (Surge, Flare, Siphon) swappable only in the Central Hub
## - Universal player-to-player and player-to-relic linking (living ropes + light cables)
const WorldMap = preload("world_map.gd")

const ROLE_SURGE := "surge"
const ROLE_FLARE := "flare"
const ROLE_SIPHON := "siphon"

const SURGE_PUSH := 1.0
const FLARE_PUSH := 0.08
const SIPHON_PUSH := 0.22

const DEFAULT_LIGHT_MAX := 100.0
const SIPHON_LIGHT_MAX := 260.0
const DORMANT_WAKE := 12.0

const DEFAULT_DURATION := 3600.0
const RESET_DELAY := 15.0
const SOLVE_HOLD := 1.2
const SLOT_POS_TOL := 72.0
const SLOT_ANG_TOL := 0.38

const LINK_RANGE := 165.0
const LINK_PLAYER_REST := 88.0
const LINK_RELIC_REST := 74.0
const LINK_BREAK := 360.0

const BOUNDS_MIN := WorldMap.BOUNDS_MIN
const BOUNDS_MAX := WorldMap.BOUNDS_MAX


static func max_light_for(role: String) -> float:
	return SIPHON_LIGHT_MAX if role == ROLE_SIPHON else DEFAULT_LIGHT_MAX


static func generate(
	puzzle_id: int = 1,
	peak_players: int = 6,
	seed_value: int = 0,
	duration: float = DEFAULT_DURATION
) -> Dictionary:
	return WorldMap.build(puzzle_id, peak_players, seed_value, duration)


static func world_capsules(piece: Dictionary) -> Array[Vector4]:
	var out: Array[Vector4] = []
	var pos: Vector2 = piece.pos
	var ang: float = piece.angle
	var ca := cos(ang)
	var sa := sin(ang)
	for c: Vector4 in piece.capsules:
		var ax := pos.x + c.x * ca - c.y * sa
		var ay := pos.y + c.x * sa + c.y * ca
		var bx := pos.x + c.z * ca - c.w * sa
		var by := pos.y + c.z * sa + c.w * ca
		out.append(Vector4(ax, ay, bx, by))
	return out


static func _local_pt_to_world(piece: Dictionary, local_pt: Vector2) -> Vector2:
	var pos: Vector2 = piece.pos
	var ang: float = piece.angle
	var ca := cos(ang)
	var sa := sin(ang)
	return Vector2(pos.x + local_pt.x * ca - local_pt.y * sa, pos.y + local_pt.x * sa + local_pt.y * ca)


static func _world_pt_to_local(piece: Dictionary, world_pt: Vector2) -> Vector2:
	var rel: Vector2 = world_pt - piece.pos
	var ang: float = -float(piece.angle)
	var ca := cos(ang)
	var sa := sin(ang)
	return Vector2(rel.x * ca - rel.y * sa, rel.x * sa + rel.y * ca)


static func closest_point_on_segment(p: Vector2, a: Vector2, b: Vector2) -> Vector2:
	var ab := b - a
	var denom := ab.length_squared()
	if denom <= 1.0e-6:
		return a
	var t := clampf((p - a).dot(ab) / denom, 0.0, 1.0)
	return a + ab * t


static func closest_points_segments(a1: Vector2, b1: Vector2, a2: Vector2, b2: Vector2) -> Array[Vector2]:
	var best_p1 := a1
	var best_p2 := closest_point_on_segment(a1, a2, b2)
	var best_d2 := best_p1.distance_squared_to(best_p2)
	var candidates := [
		[b1, closest_point_on_segment(b1, a2, b2)],
		[closest_point_on_segment(a2, a1, b1), a2],
		[closest_point_on_segment(b2, a1, b1), b2],
	]
	for pair in candidates:
		var p1: Vector2 = pair[0]
		var p2: Vector2 = pair[1]
		var d2 := p1.distance_squared_to(p2)
		if d2 < best_d2:
			best_d2 = d2
			best_p1 = p1
			best_p2 = p2
	var r := b1 - a1
	var s := b2 - a2
	var rxs := r.cross(s)
	if absf(rxs) > 1.0e-6:
		var qp := a2 - a1
		var t := qp.cross(s) / rxs
		var u := qp.cross(r) / rxs
		if t >= 0.0 and t <= 1.0 and u >= 0.0 and u <= 1.0:
			var hit := a1 + r * t
			return [hit, hit]
	return [best_p1, best_p2]


static func find_relic(puz: Dictionary, relic_id: String) -> Dictionary:
	for r: Dictionary in puz.relics:
		if r.id == relic_id:
			return r
	return {}


static func in_hub(puz: Dictionary, pos: Vector2) -> bool:
	var hub: Dictionary = puz.hub
	return pos.distance_to(hub.pos) <= float(hub.radius)


static func toggle_link_or_role(world: Dictionary, who: int) -> void:
	if not world.has("puzzle") or not world.players.has(who):
		return
	var puz: Dictionary = world.puzzle
	var p: Dictionary = world.players[who]

	# 1. If already linked, detach cleanly.
	if not String(p.get("link_kind", "")).is_empty():
		p.link_kind = ""
		p.link_target = null
		p.link_local = Vector2.ZERO
		return

	# 2. If inside the Central Sanctuary and on a Role Bud, switch role!
	if in_hub(puz, p.pos):
		for bud: Dictionary in puz.role_buds:
			if p.pos.distance_to(bud.pos) <= float(bud.radius) + 42.0:
				var next_role: String = bud.role
				p.role = next_role
				var next_max := max_light_for(next_role)
				var frac := clampf(float(p.get("light", DEFAULT_LIGHT_MAX)) / maxf(1.0, float(p.get("max_light", DEFAULT_LIGHT_MAX))), 0.35, 1.0)
				p.max_light = next_max
				p.light = maxf(next_max * frac, DORMANT_WAKE + 10.0)
				p.dormant = false
				return

	# 3. Otherwise latch onto the nearest unlocked relic surface or another swimmer.
	var best_dist := LINK_RANGE
	var best_kind := ""
	var best_target: Variant = null
	var best_local := Vector2.ZERO

	# Prefer latching onto a relic if within reach.
	for r: Dictionary in puz.relics:
		if r.get("locked", false):
			continue
		var cap_r: float = float(r.radius)
		for c: Vector4 in world_capsules(r):
			var cp := closest_point_on_segment(p.pos, Vector2(c.x, c.y), Vector2(c.z, c.w))
			var surf_d: float = p.pos.distance_to(cp) - cap_r
			if surf_d < best_dist:
				best_dist = surf_d
				best_kind = "relic"
				best_target = r.id
				best_local = _world_pt_to_local(r, cp)

	# Check nearby swimmers (avoiding cycles).
	for other_id in world.players:
		if other_id == who:
			continue
		var other: Dictionary = world.players[other_id]
		var d: float = p.pos.distance_to(other.pos)
		if d < best_dist and not _would_cycle(world.players, who, other_id):
			best_dist = d
			best_kind = "player"
			best_target = other_id
			best_local = Vector2.ZERO

	if not best_kind.is_empty():
		p.link_kind = best_kind
		p.link_target = best_target
		p.link_local = best_local


static func _would_cycle(players: Dictionary, start_id: int, target_id: int) -> bool:
	var cur := target_id
	var steps := 0
	while steps < 32 and players.has(cur):
		if cur == start_id:
			return true
		var pl: Dictionary = players[cur]
		if pl.get("link_kind", "") != "player":
			return false
		cur = int(pl.get("link_target", 0))
		steps += 1
	return false


static func respawn_at_hub(world: Dictionary, who: int) -> void:
	if not world.has("puzzle") or not world.players.has(who):
		return
	var puz: Dictionary = world.puzzle
	var p: Dictionary = world.players[who]
	p.link_kind = ""
	p.link_target = null
	p.pos = puz.hub.pos + Vector2.from_angle(float(who) * 1.1) * 210.0
	p.vel = Vector2.ZERO
	p.light = float(p.get("max_light", DEFAULT_LIGHT_MAX)) * 0.55
	p.dormant = false


static func _active_walls(puz: Dictionary) -> Array:
	var out: Array = []
	var gates: Dictionary = puz.get("gates", {})
	var def_r: float = float(puz.get("wall_radius", 44.0))
	for w in puz.walls:
		if w is Vector4:
			out.append({"a": Vector2(w.x, w.y), "b": Vector2(w.z, w.w), "r": def_r})
		elif w is Dictionary:
			var g_id: String = w.get("gate", "")
			if g_id.is_empty() or not gates.get(g_id, {}).get("open", false):
				out.append({"a": w.a, "b": w.b, "r": float(w.get("r", def_r))})
	return out


static func step(world: Dictionary, dt: float) -> void:
	if not world.has("puzzle") or world.puzzle.is_empty():
		return
	var puz: Dictionary = world.puzzle
	var walls := _active_walls(puz)
	var wall_r: float = float(puz.wall_radius)
	var b_min: Vector2 = puz.get("bounds_min", BOUNDS_MIN)
	var b_max: Vector2 = puz.get("bounds_max", BOUNDS_MAX)

	puz.elapsed += dt
	if puz.solved:
		puz.reset_timer = maxf(0.0, float(puz.reset_timer) - dt)

	# Animate gate opening progress smoothly.
	for g_id in puz.gates:
		var g: Dictionary = puz.gates[g_id]
		var target := 1.0 if g.open else 0.0
		g.progress = move_toward(float(g.progress), target, dt * 0.85)

	# 1. Update drifting Ostracod Blooms & Light Ecology (recharge, drain, Siphon transfer, dormancy).
	_step_light_ecology(world, puz, dt)

	# 2. Enforce world bounds and solid walls on players (replacing small-pond clamp).
	for p: Dictionary in world.players.values():
		var pr := 35.0
		p.pos = p.pos.clamp(b_min + Vector2(pr, pr), b_max - Vector2(pr, pr))
		for w: Dictionary in walls:
			var cp := closest_point_on_segment(p.pos, w.a, w.b)
			var diff: Vector2 = p.pos - cp
			var min_d := pr + float(w.r)
			var d2 := diff.length_squared()
			if d2 < min_d * min_d:
				var d := sqrt(d2)
				var n := diff / d if d > 1.0e-4 else Vector2.RIGHT
				p.pos = cp + n * min_d
				var vn: float = p.vel.dot(n)
				if vn < 0.0:
					p.vel -= n * vn

	# 3. Substepped rigid-body integration for all relics + universal linking ropes!
	var substeps := 4
	var h := dt / float(substeps)
	for _s in substeps:
		_step_links(world, puz, h)
		for relic: Dictionary in puz.relics:
			if relic.get("locked", false):
				relic.vel = Vector2.ZERO
				relic.ang_vel = 0.0
				relic.push_energy = move_toward(float(relic.get("push_energy", 0.0)), 0.0, h * 4.0)
				continue
			_step_relic(world, puz, relic, walls, wall_r, b_min, b_max, h)

	# 4. Check shape-matching carved stone slots (position + orientation) and gate unlocks.
	_step_slots(puz, dt)
	# Keep legacy aliases synced.
	if not puz.relics.is_empty():
		puz.piece = puz.relics[0]


static func _step_light_ecology(world: Dictionary, puz: Dictionary, dt: float) -> void:
	var t: float = float(puz.elapsed)
	# Drift midwater Ostracod Blooms in gentle figure-8 currents and regrow biomass.
	for bloom: Dictionary in puz.blooms:
		var ph: float = float(bloom.phase)
		var anc: Vector2 = bloom.anchor
		bloom.pos = anc + Vector2(sin(t * 0.24 + ph) * 140.0, cos(t * 0.19 + ph * 1.3) * 85.0)
		bloom.charge = minf(1.0, float(bloom.charge) + dt * 0.045)

	var streams: Array = []

	for id in world.players:
		var p: Dictionary = world.players[id]
		var role: String = p.get("role", ROLE_SURGE)
		var max_l: float = float(p.get("max_light", max_light_for(role)))
		var light: float = float(p.get("light", max_l))
		var is_siphon := role == ROLE_SIPHON

		# Passive & activity drain outside Central Sanctuary
		if in_hub(puz, p.pos):
			light = minf(max_l, light + 14.0 * dt)
		else:
			var drive_mag: float = p.get("drive", Vector2.ZERO).length()
			var drain := (0.42 if is_siphon else 0.68) + drive_mag * (0.28 if is_siphon else 0.45)
			if p.get("glow", 0.0) > 0.4:
				drain += 0.35
			light = maxf(0.0, light - drain * dt)

		# Recharge from Sunlit Shallows & Abyssal Vents
		for ls: Dictionary in puz.light_sources:
			if p.pos.distance_to(ls.pos) <= float(ls.radius):
				var rate: float = float(ls.rate) * (2.25 if is_siphon else 1.0)
				light = minf(max_l, light + rate * dt)

		# Eat drifting Ostracod Blooms for burst kleptoluminescence
		for bloom: Dictionary in puz.blooms:
			if float(bloom.charge) > 0.02 and p.pos.distance_to(bloom.pos) <= float(bloom.radius) + 25.0:
				var need := max_l - light
				if need > 0.5:
					var take := minf(float(bloom.charge), dt * (0.65 if is_siphon else 0.35))
					bloom.charge = maxf(0.0, float(bloom.charge) - take)
					light = minf(max_l, light + take * 95.0)

		p.light = light
		if light <= 0.01:
			p.dormant = true
		elif p.get("dormant", false) and light >= DORMANT_WAKE:
			p.dormant = false

	# Siphon proximity light transfer + Linked chain light conduction!
	var ids: Array = world.players.keys()
	for id in ids:
		var p: Dictionary = world.players[id]
		if p.get("role", ROLE_SURGE) == ROLE_SIPHON and float(p.light) > 15.0 and not p.get("dormant", false):
			var boost := 1.45 if float(p.get("glow", 0.0)) > 0.3 else 1.0
			for other_id in ids:
				if other_id == id:
					continue
				var other: Dictionary = world.players[other_id]
				var o_max: float = float(other.get("max_light", DEFAULT_LIGHT_MAX))
				if float(other.light) >= o_max - 0.5:
					continue
				var d: float = p.pos.distance_to(other.pos)
				if d <= 230.0:
					var amount := minf(o_max - float(other.light), minf(float(p.light) - 10.0, 28.0 * boost * dt))
					if amount > 0.0:
						p.light -= amount
						other.light += amount
						if other.get("dormant", false) and float(other.light) >= DORMANT_WAKE:
							other.dormant = false
						streams.append({"from": p.pos, "to": other.pos, "strength": clampf(amount / (dt * 30.0), 0.2, 1.0)})

		# Linked chain power cable: light flows down player-to-player links!
		if p.get("link_kind", "") == "player":
			var tid := int(p.get("link_target", 0))
			if world.players.has(tid):
				var other: Dictionary = world.players[tid]
				var frac_a := float(p.light) / maxf(1.0, float(p.max_light))
				var frac_b := float(other.light) / maxf(1.0, float(other.max_light))
				if absf(frac_a - frac_b) > 0.04:
					var donor: Dictionary = p if frac_a > frac_b else other
					var recv: Dictionary = other if frac_a > frac_b else p
					if float(donor.light) > 12.0:
						var rate := 36.0 if donor.role == ROLE_SIPHON else 20.0
						var flow := minf(float(recv.max_light) - float(recv.light), minf(float(donor.light) - 8.0, rate * dt))
						if flow > 0.0:
							donor.light -= flow
							recv.light += flow
							if recv.get("dormant", false) and float(recv.light) >= DORMANT_WAKE:
								recv.dormant = false
							streams.append({"from": donor.pos, "to": recv.pos, "strength": 0.75})

	puz["light_streams"] = streams


static func _step_links(world: Dictionary, puz: Dictionary, h: float) -> void:
	for id in world.players:
		var p: Dictionary = world.players[id]
		var kind: String = p.get("link_kind", "")
		if kind.is_empty():
			continue
		if kind == "player":
			var tid := int(p.get("link_target", 0))
			if not world.players.has(tid):
				p.link_kind = ""
				p.link_target = null
				continue
			var other: Dictionary = world.players[tid]
			var diff: Vector2 = p.pos - other.pos
			var dist := diff.length()
			if dist > LINK_BREAK:
				p.link_kind = ""
				p.link_target = null
				continue
			if dist > LINK_PLAYER_REST and dist > 1.0e-4:
				var n := diff / dist
				var stretch := dist - LINK_PLAYER_REST
				var corr := n * (stretch * 0.5)
				p.pos -= corr
				other.pos += corr
				var rv: Vector2 = p.vel - other.vel
				var vn := rv.dot(n)
				if vn > 0.0:
					p.vel -= n * (vn * 0.45)
					other.vel += n * (vn * 0.45)
		elif kind == "relic":
			var rid := String(p.get("link_target", ""))
			var relic := find_relic(puz, rid)
			if relic.is_empty() or relic.get("locked", false):
				p.link_kind = ""
				p.link_target = null
				continue
			var attach_w := _local_pt_to_world(relic, p.get("link_local", Vector2.ZERO))
			var diff: Vector2 = p.pos - attach_w
			var dist := diff.length()
			if dist > LINK_BREAK:
				p.link_kind = ""
				p.link_target = null
				continue
			if dist > LINK_RELIC_REST and dist > 1.0e-4:
				var n := diff / dist
				var stretch := dist - LINK_RELIC_REST
				# Pull the player gently back and transmit real pulling force + torque to the relic!
				p.pos -= n * (stretch * 0.42)
				var pull_mult := _player_force_scale(p)
				var drive_pull := maxf(0.0, p.get("drive", Vector2.ZERO).dot(n))
				var pull_mag := pull_mult * (stretch * 42.0 + drive_pull * 1150.0)
				if pull_mag > 0.0:
					var f := n * pull_mag
					var r_arm: Vector2 = attach_w - relic.pos
					var inv_m: float = 1.0 / maxf(0.1, float(relic.mass))
					var inv_i: float = 1.0 / maxf(1.0, float(relic.inertia))
					relic.vel += f * inv_m * h
					relic.ang_vel += r_arm.cross(f) * inv_i * h
					relic.push_point = attach_w
					relic.push_energy = maxf(float(relic.get("push_energy", 0.0)), clampf(pull_mag / 850.0, 0.0, 1.0))


static func _player_force_scale(p: Dictionary) -> float:
	if p.get("dormant", false):
		return 0.0
	var role: String = p.get("role", ROLE_SURGE)
	var base := SURGE_PUSH if role == ROLE_SURGE else (SIPHON_PUSH if role == ROLE_SIPHON else FLARE_PUSH)
	var light_frac := clampf(float(p.get("light", 100.0)) / 25.0, 0.35, 1.0)
	return base * light_frac


static func _step_relic(
	world: Dictionary,
	puz: Dictionary,
	piece: Dictionary,
	walls: Array,
	wall_r: float,
	b_min: Vector2,
	b_max: Vector2,
	h: float
) -> void:
	var inv_m: float = 1.0 / maxf(0.1, float(piece.mass))
	var inv_i: float = 1.0 / maxf(1.0, float(piece.inertia))
	var cap_r: float = float(piece.radius)
	var force := Vector2.ZERO
	var torque := 0.0
	var push_energy := 0.0
	var push_accum := Vector2.ZERO
	var push_weight := 0.0
	var caps := world_capsules(piece)

	for p: Dictionary in world.players.values():
		var strength := _player_force_scale(p)
		var pr := 35.0
		for c: Vector4 in caps:
			var cp := closest_point_on_segment(p.pos, Vector2(c.x, c.y), Vector2(c.z, c.w))
			var diff: Vector2 = p.pos - cp
			var min_d := pr + cap_r
			var dist2 := diff.length_squared()
			if dist2 < min_d * min_d:
				var dist := sqrt(dist2)
				var n := diff / dist if dist > 1.0e-4 else Vector2.RIGHT
				var pen := min_d - dist
				p.pos += n * pen
				var into := -n
				var drive: Vector2 = p.get("drive", Vector2.ZERO)
				var drive_push := maxf(0.0, drive.dot(into))
				var r_arm: Vector2 = (cp + n * cap_r) - piece.pos
				var rel_vel: Vector2 = p.vel - (
					piece.vel + Vector2(-piece.ang_vel * r_arm.y, piece.ang_vel * r_arm.x)
				)
				var approach := maxf(0.0, rel_vel.dot(into))
				var mag := strength * (drive_push * 1350.0 + approach * 1.8 + pen * 24.0)
				if mag > 0.0:
					var f := into * mag
					force += f
					torque += r_arm.cross(f)
					push_energy += mag
					push_accum += (cp + n * cap_r) * mag
					push_weight += mag
					# Exerting push force burns extra light for Surges.
					if p.get("role", ROLE_SURGE) == ROLE_SURGE and drive_push > 0.2:
						p.light = maxf(0.0, float(p.light) - drive_push * 1.6 * h)
				var vn: float = p.vel.dot(n)
				if vn < 0.0:
					p.vel -= n * vn * 0.85

	piece.vel += force * inv_m * h
	piece.ang_vel += torque * inv_i * h
	piece.vel *= exp(-2.0 * h)
	piece.ang_vel *= exp(-2.6 * h)
	piece.vel = piece.vel.limit_length(240.0)
	piece.ang_vel = clampf(piece.ang_vel, -1.8, 1.8)

	piece.pos += piece.vel * h
	piece.angle = wrapf(piece.angle + piece.ang_vel * h, -PI, PI)

	_resolve_piece_environment(piece, walls, wall_r, b_min, b_max, inv_m, inv_i)

	if push_weight > 0.0:
		piece.push_point = push_accum / push_weight
	piece.push_energy = move_toward(
		float(piece.get("push_energy", 0.0)),
		clampf(push_energy / 900.0, 0.0, 1.0),
		h * 6.0
	)


static func _step_slots(puz: Dictionary, dt: float) -> void:
	for slot: Dictionary in puz.slots:
		if slot.get("locked", false):
			continue
		var relic := find_relic(puz, String(slot.relic_id))
		if relic.is_empty():
			continue
		var dist: float = relic.pos.distance_to(slot.pos)
		var ang_err := absf(angle_difference(float(relic.angle), float(slot.angle)))
		if dist <= SLOT_POS_TOL and ang_err <= SLOT_ANG_TOL:
			slot.hold = float(slot.hold) + dt
			# Gently guide the relic into the carved stone recess once seated.
			if float(slot.hold) > 0.25:
				relic.pos = relic.pos.lerp(slot.pos, 1.0 - exp(-dt * 4.5))
				relic.angle = lerp_angle(float(relic.angle), float(slot.angle), 1.0 - exp(-dt * 4.5))
			if slot.is_grand:
				puz.solve_hold = float(slot.hold)
			if float(slot.hold) >= SOLVE_HOLD:
				slot.locked = true
				relic.locked = true
				relic.pos = slot.pos
				relic.angle = slot.angle
				relic.vel = Vector2.ZERO
				relic.ang_vel = 0.0
				var gate_id: String = slot.get("unlocks_gate", "")
				if not gate_id.is_empty() and puz.gates.has(gate_id):
					puz.gates[gate_id].open = true
				if slot.is_grand and not puz.solved:
					puz.solved = true
					puz.solved_at = puz.elapsed
					puz.reset_timer = RESET_DELAY
		else:
			slot.hold = maxf(0.0, float(slot.hold) - dt * 1.5)
			if slot.is_grand:
				puz.solve_hold = float(slot.hold)


static func _resolve_piece_environment(
	piece: Dictionary,
	walls: Array,
	wall_r: float,
	b_min: Vector2,
	b_max: Vector2,
	inv_m: float,
	inv_i: float
) -> void:
	var cap_r: float = float(piece.radius)
	var min_x := b_min.x + cap_r
	var max_x := b_max.x - cap_r
	var min_y := b_min.y + cap_r
	var max_y := b_max.y - cap_r

	for _iter in 4:
		var any_hit := false
		for cap_idx in piece.capsules.size():
			var lc: Vector4 = piece.capsules[cap_idx]
			var a := _local_pt_to_world(piece, Vector2(lc.x, lc.y))
			var b := _local_pt_to_world(piece, Vector2(lc.z, lc.w))
			for w: Dictionary in walls:
				var pair := closest_points_segments(a, b, w.a, w.b)
				if _push_piece_out(piece, pair[0], cap_r, pair[1], float(w.r), inv_m, inv_i):
					any_hit = true
					a = _local_pt_to_world(piece, Vector2(lc.x, lc.y))
					b = _local_pt_to_world(piece, Vector2(lc.z, lc.w))
			for end_pt: Vector2 in [a, b]:
				var ep := end_pt
				if ep.x < min_x:
					if _push_piece_plane(piece, ep, Vector2.RIGHT, min_x - ep.x, inv_m, inv_i):
						any_hit = true
				elif ep.x > max_x:
					if _push_piece_plane(piece, ep, Vector2.LEFT, ep.x - max_x, inv_m, inv_i):
						any_hit = true
				if ep.y < min_y:
					if _push_piece_plane(piece, ep, Vector2.DOWN, min_y - ep.y, inv_m, inv_i):
						any_hit = true
				elif ep.y > max_y:
					if _push_piece_plane(piece, ep, Vector2.UP, ep.y - max_y, inv_m, inv_i):
						any_hit = true
		if not any_hit:
			break


static func _push_piece_out(
	piece: Dictionary,
	piece_pt: Vector2,
	piece_r: float,
	obs_pt: Vector2,
	obs_r: float,
	inv_m: float,
	inv_i: float
) -> bool:
	var diff := piece_pt - obs_pt
	var min_d := piece_r + obs_r
	var d2 := diff.length_squared()
	if d2 >= min_d * min_d:
		return false
	var d := sqrt(d2)
	var n := diff / d if d > 1.0e-4 else Vector2.RIGHT
	return _push_piece_plane(piece, piece_pt, n, min_d - d, inv_m, inv_i)


static func _push_piece_plane(
	piece: Dictionary,
	contact_pt: Vector2,
	n: Vector2,
	pen: float,
	inv_m: float,
	inv_i: float
) -> bool:
	if pen <= 0.0:
		return false
	var r_arm: Vector2 = contact_pt - piece.pos
	var rn := r_arm.cross(n)
	var denom := inv_m + rn * rn * inv_i
	if denom <= 1.0e-9:
		return false
	var lambda := pen / denom
	piece.pos += n * (lambda * inv_m)
	piece.angle = wrapf(piece.angle + rn * lambda * inv_i, -PI, PI)

	var v_pt: Vector2 = piece.vel + Vector2(-piece.ang_vel * r_arm.y, piece.ang_vel * r_arm.x)
	var vn := v_pt.dot(n)
	if vn < 0.0:
		var j := -(1.0 + 0.08) * vn / denom
		piece.vel += n * (j * inv_m)
		piece.ang_vel += rn * j * inv_i
	return true
