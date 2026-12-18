extends RefCounted
## Host-only simulation. The state dictionary is also a complete render snapshot
## for late joins. Commands carry cumulative edge counts for taps between ticks.
const Habitat = preload("habitat.gd")
const Segments = preload("segments.gd")
const Puzzle = preload("puzzle.gd")
const RADIUS := 35.0
const SPEED := Segments.Swim.MAX_SPEED
const PING_LIFETIME := 2.4

var segments := Segments.new()
var previous := {}
var state := {
	"players": {},
	"segments": {},
	"rocks": Habitat.REEF,
	"time": 0.0
}


func _init() -> void:
	# Both cells belong to the pond. Joining, leaving and swimming past them
	# never grant extra copies. Drag onto the end of a colony or whistle.
	segments.spawn(state, "lantern", Vector2(-204, -18))
	segments.spawn(state, "echo", Vector2(-120, 125))


func start_puzzle(
	puzzle_id: int = 1,
	peak_players: int = 6,
	seed_value: int = 0,
	duration: float = Puzzle.DEFAULT_DURATION
) -> void:
	# Remove starter sandbox cells in puzzle mode (code stays intact for sandbox/tests).
	state.segments.clear()
	segments.pulls.clear()
	segments.hands.clear()
	segments.recordings.clear()
	state["puzzle"] = Puzzle.generate(puzzle_id, peak_players, seed_value, duration)
	# Reposition any existing players to the staging bay on the left of the puzzle.
	var idx := 0
	for id in state.players:
		var p: Dictionary = state.players[id]
		p.pos = _puzzle_spawn(idx)
		p.vel = Vector2.ZERO
		p.z = Habitat.MID
		p.tail.clear()
		idx += 1


func load_puzzle(puzzle_dict: Dictionary) -> void:
	state["puzzle"] = puzzle_dict


func _puzzle_spawn(index: int) -> Vector2:
	# Spawn in a clean ring inside the Central Sanctuary around the Grand Socket.
	var ring := index / 8
	var slot := index % 8
	var ang := float(slot) / 8.0 * TAU + 0.4 + float(ring) * 0.35
	return Vector2.from_angle(ang) * (230.0 + float(ring) * 75.0)


func _pick_role() -> String:
	var surges := 0
	var flares := 0
	var siphons := 0
	for p: Dictionary in state.players.values():
		var r: String = p.get("role", Puzzle.ROLE_SURGE)
		if r == Puzzle.ROLE_FLARE:
			flares += 1
		elif r == Puzzle.ROLE_SIPHON:
			siphons += 1
		else:
			surges += 1
	if surges == 0:
		return Puzzle.ROLE_SURGE
	if flares == 0:
		return Puzzle.ROLE_FLARE
	if siphons == 0:
		return Puzzle.ROLE_SIPHON
	if flares * 3 <= surges:
		return Puzzle.ROLE_FLARE
	if siphons * 3 <= surges:
		return Puzzle.ROLE_SIPHON
	return Puzzle.ROLE_SURGE


func add_player(id: int, forced_role: String = "") -> void:
	if id in state.players or id <= 0:
		return
	var valid_roles := [Puzzle.ROLE_SURGE, Puzzle.ROLE_FLARE, Puzzle.ROLE_SIPHON]
	var role := forced_role if forced_role in valid_roles else _pick_role()
	var max_l := Puzzle.max_light_for(role)
	var spawn_pos: Vector2
	if state.has("puzzle"):
		spawn_pos = _puzzle_spawn(state.players.size())
	else:
		var offset := Vector2(-92 * (state.players.size() / 4.0), -92 * (state.players.size() % 4))
		spawn_pos = Vector2(-380, 70) + offset
	state.players[id] = {
		"pos": spawn_pos,
		"dir": Vector2.RIGHT,
		"vel": Vector2.ZERO,
		"z": Habitat.MID,
		"role": role,
		"light": max_l,
		"max_light": max_l,
		"dormant": false,
		"link_kind": "",
		"link_target": null,
		"link_local": Vector2.ZERO,
		"tail": [],
		"glow": 0.0,
		"whistle": 0.0,
		"held": 0,
		"pulse": 0.0,
		"ping_pos": spawn_pos,
		"ping_age": PING_LIFETIME,
		"phase": 0.7 * id,
		"squeeze": Vector2.ZERO,
		"squeeze_rate": Vector2.ZERO,
		"turn": 0.0,
		"drive": Vector2.ZERO,
		"effort": 0.0,
	}
	previous[id] = {}


func remove_player(id: int) -> void:
	if state.players.has(id):
		segments.release_all(state, id)
		state.players.erase(id)
		previous.erase(id)


func _count(cmd: Dictionary, key: String, fallback := 0) -> int:
	var value = cmd.get(key, fallback)
	return value if value is int else fallback


func _vector(cmd: Dictionary, key: String, fallback: Vector2) -> Vector2:
	var value = cmd.get(key)
	return value if value is Vector2 and value.is_finite() else fallback


func _input(who: int, cmd: Dictionary, dt: float) -> void:
	var p: Dictionary = state.players[who]
	var old: Dictionary = previous[who]
	var edges := {}
	for key in ["press", "depth", "flash", "recall", "link", "respawn"]:
		edges[key] = _count(cmd, key, old.get(key, 0))
	var dz: int = edges.depth - old.get("depth", 0)
	p.whistle = maxf(0.0, p.whistle - dt * 1.55)
	p.pulse = maxf(0.0, p.pulse - dt)
	p.ping_age = minf(PING_LIFETIME, p.get("ping_age", PING_LIFETIME) + dt)
	if dz and not segments.pulls.has(who) and not state.has("puzzle"):
		p.z = clampi(p.z + dz, Habitat.LOW, Habitat.HIGH)
		for i in p.tail:
			state.segments[i].z = p.z
	if edges.flash != old.get("flash", 0):
		var is_flare: bool = p.get("role", Puzzle.ROLE_SURGE) == Puzzle.ROLE_FLARE
		if not state.has("puzzle") or not p.get("dormant", false):
			p.pulse = 0.28 if is_flare else 0.23
			p.ping_pos = p.pos
			p.ping_age = 0.0
			if state.has("puzzle") and not Puzzle.in_hub(state.puzzle, p.pos):
				p.light = maxf(0.0, float(p.get("light", 100.0)) - (4.0 if is_flare else 2.0))
	if state.has("puzzle") and edges.link != old.get("link", 0):
		Puzzle.toggle_link_or_role(state, who)
	if state.has("puzzle") and edges.respawn != old.get("respawn", 0):
		Puzzle.respawn_at_hub(state, who)
	var lit: bool = (p.pulse > 0.0 or cmd.get("signal_on", false)) and not p.get("dormant", false)
	p.glow = move_toward(p.glow, 1.0 if lit else 0.0, dt * (13.0 if lit else 6.0))
	if edges.recall != old.get("recall", 0):
		segments.whistle(state, who)
	segments.pointer(
		state,
		who,
		edges.press != old.get("press", 0),
		bool(cmd.get("down", false)),
		_count(cmd, "target"),
		_vector(cmd, "aim", p.pos)
	)
	previous[who] = edges

	var raw_drive := _vector(cmd, "move", Vector2.ZERO).limit_length(1.0)
	if state.has("puzzle"):
		if p.get("dormant", false):
			raw_drive *= 0.16
		elif float(p.get("light", 100.0)) < 25.0:
			raw_drive *= clampf(float(p.light) / 25.0, 0.45, 1.0)
	p.drive = raw_drive


func step(dt: float, commands: Dictionary) -> void:
	if dt <= 0.0:
		return
	state.time += dt
	for who in state.players:
		_input(who, commands.get(who, {}), dt)
	segments.step(state, dt)
	if state.has("puzzle"):
		Puzzle.step(state, dt)
