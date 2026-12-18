extends RefCounted
## Records compact JSONL replay snapshots for each puzzle period so a timelapse
## video of the swarming colony can be rendered when the puzzle completes.
const Puzzle = preload("res://sim/puzzle.gd")
const Pond = preload("res://sim/pond.gd")

const SAMPLE_INTERVAL := 0.5

var active_path := ""
var _file: FileAccess = null
var _accum := 0.0
var _frame_count := 0


func begin(data_dir: String, puzzle: Dictionary) -> String:
	close()
	if data_dir.is_empty():
		return ""
	var replays_dir := data_dir.path_join("replays")
	DirAccess.make_dir_recursive_absolute(replays_dir)
	var pid: int = int(puzzle.get("id", 1))
	active_path = replays_dir.path_join("puzzle_%04d.jsonl" % pid)
	_file = FileAccess.open(active_path, FileAccess.WRITE)
	if _file == null:
		push_error("ReplayRecorder: could not open %s" % active_path)
		active_path = ""
		return ""
	_accum = SAMPLE_INTERVAL
	_frame_count = 0

	var walls_json: Array = []
	for w in puzzle.walls:
		if w is Vector4:
			walls_json.append([_r(w.x), _r(w.y), _r(w.z), _r(w.w), ""])
		elif w is Dictionary:
			walls_json.append([_r(w.a.x), _r(w.a.y), _r(w.b.x), _r(w.b.y), String(w.get("gate", ""))])
	var relics_meta: Array = []
	for r: Dictionary in puzzle.get("relics", []):
		var caps: Array = []
		for c: Vector4 in r.capsules:
			caps.append([_r(c.x), _r(c.y), _r(c.z), _r(c.w)])
		relics_meta.append({
			"id": r.id,
			"is_grand": bool(r.get("is_grand", false)),
			"radius": _r(float(r.radius)),
			"capsules": caps,
		})
	var slots_meta: Array = []
	for sl: Dictionary in puzzle.get("slots", []):
		slots_meta.append({
			"id": sl.id,
			"relic_id": sl.relic_id,
			"pos": [_r(sl.pos.x), _r(sl.pos.y)],
			"angle": _r3(float(sl.angle)),
			"is_grand": bool(sl.get("is_grand", false)),
		})
	var sources_meta: Array = []
	for ls: Dictionary in puzzle.get("light_sources", []):
		sources_meta.append([String(ls.kind), _r(ls.pos.x), _r(ls.pos.y), _r(float(ls.radius))])

	var b_min: Vector2 = puzzle.get("bounds_min", Puzzle.BOUNDS_MIN)
	var b_max: Vector2 = puzzle.get("bounds_max", Puzzle.BOUNDS_MAX)
	var header := {
		"type": "header",
		"puzzle_id": pid,
		"seed": int(puzzle.get("seed", 0)),
		"peak_players": int(puzzle.get("peak_players", 6)),
		"duration": _r(float(puzzle.get("duration", Puzzle.DEFAULT_DURATION))),
		"started_unix": int(Time.get_unix_time_from_system()),
		"bounds": [[b_min.x, b_min.y], [b_max.x, b_max.y]],
		"wall_radius": _r(float(puzzle.get("wall_radius", 32.0))),
		"walls": walls_json,
		"relics": relics_meta,
		"slots": slots_meta,
		"light_sources": sources_meta,
		"goal": [_r(puzzle.goal.pos.x), _r(puzzle.goal.pos.y), _r(float(puzzle.goal.radius))],
	}
	_file.store_line(JSON.stringify(header))
	_file.flush()
	return active_path


func tick(state: Dictionary, dt: float, force: bool = false) -> void:
	if _file == null or not state.has("puzzle"):
		return
	if state.players.is_empty() and not force:
		return
	_accum += dt
	if not force and _accum < SAMPLE_INTERVAL:
		return
	_accum = 0.0
	var puz: Dictionary = state.puzzle
	var relics_arr: Array = []
	for r: Dictionary in puz.get("relics", []):
		relics_arr.append([r.id, _r(r.pos.x), _r(r.pos.y), _r3(float(r.angle)), 1 if r.get("locked", false) else 0])
	var open_gates: Array = []
	for gid in puz.get("gates", {}):
		if puz.gates[gid].get("open", false):
			open_gates.append(gid)
	var players_arr: Array = []
	for id in state.players:
		var p: Dictionary = state.players[id]
		var role: String = p.get("role", Puzzle.ROLE_SURGE)
		var role_int := 1 if role == Puzzle.ROLE_FLARE else (2 if role == Puzzle.ROLE_SIPHON else 0)
		var pinging := 1 if float(p.get("ping_age", Pond.PING_LIFETIME)) < 0.6 else 0
		players_arr.append([id, _r(p.pos.x), _r(p.pos.y), role_int, _r2(float(p.glow)), pinging])
	var frame := {
		"type": "frame",
		"t": _r2(float(puz.elapsed)),
		"relics": relics_arr,
		"open_gates": open_gates,
		"players": players_arr,
	}
	_file.store_line(JSON.stringify(frame))
	_frame_count += 1
	if _frame_count % 20 == 0:
		_file.flush()


func finish(reason: String, puzzle: Dictionary, observed_peak: int) -> String:
	var finished_path := active_path
	if _file != null:
		var footer := {
			"type": "end",
			"reason": reason,
			"puzzle_id": int(puzzle.get("id", 1)),
			"elapsed": _r2(float(puzzle.get("elapsed", 0.0))),
			"solved": bool(puzzle.get("solved", false)),
			"observed_peak": observed_peak,
			"frames": _frame_count,
			"ended_unix": int(Time.get_unix_time_from_system()),
		}
		_file.store_line(JSON.stringify(footer))
		_file.flush()
	close()
	return finished_path


func close() -> void:
	if _file != null:
		_file.close()
		_file = null


static func _r(v: float) -> float:
	return snappedf(v, 0.1)


static func _r2(v: float) -> float:
	return snappedf(v, 0.01)


static func _r3(v: float) -> float:
	return snappedf(v, 0.001)
