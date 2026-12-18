extends RefCounted
## Authoritative dedicated pond server for massively-ish multiplayer co-op.
## Runs sim/pond.gd at 60 Hz, broadcasts compact 20 Hz deltas, scales puzzles to
## peak player count, persists progress, and records JSONL replays for timelapses.
const Pond = preload("res://sim/pond.gd")
const Puzzle = preload("res://sim/puzzle.gd")
const Session = preload("res://net/session.gd")
const ReplayRecorder = preload("res://net/replay_recorder.gd")

const MAX_PLAYERS := 100
const HANDSHAKE_MS := 8000
const MAX_FRAME := 256 * 1024
const MAX_INPUT := 8192
const TICK_DT := 1.0 / 60.0
const SNAPSHOT_STRIDE := 2  # 30 Hz dynamic broadcasts for smooth client interpolation
const SAVE_INTERVAL := 15.0


class Peer:
	var socket := WebSocketPeer.new()
	var created := Time.get_ticks_msec()
	var closing := 0
	var id := 0


var tcp_server := TCPServer.new()
var sim := Pond.new()
var recorder := ReplayRecorder.new()

var data_dir := ""
var puzzle_duration := Puzzle.DEFAULT_DURATION
var default_peak := 6
var auto_render_replays := false

var puzzle_id := 1
var current_peak := 0
var history_peaks: Array[int] = []
var last_finished_replay := ""

var _peers: Array[Peer] = []
var _commands: Dictionary = {}
var _next_id := 1
var _tick := 0
var _save_accum := 0.0
var _solved_recorded := false


func start(
	port: int = 9080,
	bind_address: String = "0.0.0.0",
	persist_dir: String = "",
	duration: float = Puzzle.DEFAULT_DURATION,
	initial_peak: int = 6
) -> Error:
	data_dir = persist_dir
	puzzle_duration = maxf(10.0, duration)
	default_peak = clampi(initial_peak, 1, MAX_PLAYERS)
	if not data_dir.is_empty():
		DirAccess.make_dir_recursive_absolute(data_dir)
	var err := tcp_server.listen(port, bind_address)
	if err != OK:
		return err
	if not _load_state():
		_start_new_puzzle(1, default_peak)
	return OK


func get_local_port() -> int:
	return tcp_server.get_local_port()


func player_count() -> int:
	return sim.state.players.size()


func poll_network() -> void:
	while tcp_server.is_connection_available():
		var tcp := tcp_server.take_connection()
		tcp.set_no_delay(true)
		var peer := Peer.new()
		peer.socket.inbound_buffer_size = MAX_FRAME * 2
		peer.socket.outbound_buffer_size = MAX_FRAME * 2
		if _peers.size() < MAX_PLAYERS + 16 and peer.socket.accept_stream(tcp) == OK:
			_peers.append(peer)

	var now := Time.get_ticks_msec()
	for i in range(_peers.size() - 1, -1, -1):
		var peer := _peers[i]
		var ws := peer.socket
		ws.poll()
		if peer.closing > 0:
			if ws.get_ready_state() == WebSocketPeer.STATE_CLOSED or now - peer.closing > 1500:
				_peers.remove_at(i)
			continue
		if ws.get_ready_state() >= WebSocketPeer.STATE_CLOSING:
			_drop(peer, "Disconnected")
			continue
		if peer.id == 0 and now - peer.created > HANDSHAKE_MS:
			_drop(peer, "Handshake timed out")
			continue
		if ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
			for _n in range(mini(64, ws.get_available_packet_count())):
				var data := ws.get_packet()
				if peer.id == 0 and ws.was_string_packet() and data.size() <= 128:
					_handshake(peer, data.get_string_from_utf8())
				elif peer.id > 0 and not ws.was_string_packet() and data.size() <= MAX_INPUT:
					_receive_input(peer, data)
				else:
					_drop(peer, "Invalid message")
				if peer.closing > 0:
					break


func step_tick(dt: float = TICK_DT) -> void:
	_tick += 1
	sim.step(dt, _commands)
	var puz: Dictionary = sim.state.puzzle

	# Record replay frame (0.5s cadence while players are active, or immediately upon solve).
	var just_solved: bool = puz.solved and not _solved_recorded
	if just_solved:
		_solved_recorded = true
		recorder.tick(sim.state, dt, true)
		_save_state()
	else:
		recorder.tick(sim.state, dt, false)

	# Check puzzle completion / timeout transition.
	var should_rotate := false
	var end_reason := ""
	if puz.solved and puz.reset_timer <= 0.0:
		should_rotate = true
		end_reason = "solved"
	elif not puz.solved and puz.elapsed >= puz.duration:
		should_rotate = true
		end_reason = "timeout"

	if should_rotate:
		_rotate_puzzle(end_reason)
		return

	# Periodic persistence so Fly.io restarts resume smoothly.
	_save_accum += dt
	if _save_accum >= SAVE_INTERVAL:
		_save_accum = 0.0
		_save_state()

	# Broadcast compact dynamic snapshot at 20 Hz.
	if _tick % SNAPSHOT_STRIDE == 0 and not _peers.is_empty():
		_broadcast_delta()


func shutdown() -> void:
	_save_state()
	recorder.close()
	for peer in _peers:
		if peer.socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
			peer.socket.close(1001, "Server shutting down")
	tcp_server.stop()


func _handshake(peer: Peer, text: String) -> void:
	var parts := text.split(" ", false)
	if parts.size() != 2 or parts[0] != "POND_JOIN":
		_drop(peer, "Invalid handshake")
		return
	if parts[1] != Session.BUILD:
		_drop(peer, "Different game build")
		return
	if sim.state.players.size() >= MAX_PLAYERS:
		_drop(peer, "Pond is full")
		return
	peer.id = _next_id
	_next_id += 1
	sim.add_player(peer.id)
	var count: int = sim.state.players.size()
	if count > current_peak:
		current_peak = count
	var role: String = sim.state.players[peer.id].role
	peer.socket.send_text("POND %d %s" % [peer.id, role])
	_send_full(peer)


func _receive_input(peer: Peer, data: PackedByteArray) -> void:
	var cmd: Variant = bytes_to_var(data)
	if cmd is Dictionary and Session.valid_input(cmd):
		_commands[peer.id] = cmd


func _send_full(peer: Peer) -> void:
	if peer.socket.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return
	var payload := var_to_bytes({
		"kind": "full",
		"state": sim.state,
		"current_peak": current_peak,
	})
	if peer.socket.get_current_outbound_buffered_amount() < MAX_FRAME:
		peer.socket.put_packet(payload)


func _broadcast_full() -> void:
	var payload := var_to_bytes({
		"kind": "full",
		"state": sim.state,
		"current_peak": current_peak,
	})
	for peer in _peers:
		if peer.id > 0 and peer.closing == 0 and peer.socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
			if peer.socket.get_current_outbound_buffered_amount() < MAX_FRAME:
				peer.socket.put_packet(payload)


func _broadcast_delta() -> void:
	var puz: Dictionary = sim.state.puzzle
	var relics_d: Array = []
	for r: Dictionary in puz.get("relics", []):
		relics_d.append({
			"id": r.id,
			"pos": r.pos,
			"angle": r.angle,
			"vel": r.vel,
			"ang_vel": r.ang_vel,
			"locked": r.get("locked", false),
			"push_energy": r.get("push_energy", 0.0),
			"push_point": r.get("push_point", r.pos),
		})
	var slots_d: Array = []
	for sl: Dictionary in puz.get("slots", []):
		slots_d.append({"id": sl.id, "hold": sl.hold, "locked": sl.locked})
	var blooms_d: Array = []
	for bl: Dictionary in puz.get("blooms", []):
		blooms_d.append({"id": bl.id, "pos": bl.pos, "charge": bl.charge})
	var delta := {
		"kind": "delta",
		"time": sim.state.time,
		"puzzle_id": puz.id,
		"elapsed": puz.elapsed,
		"duration": puz.duration,
		"solved": puz.solved,
		"solve_hold": puz.solve_hold,
		"reset_timer": puz.reset_timer,
		"peak_players": puz.peak_players,
		"current_peak": current_peak,
		"relics": relics_d,
		"slots": slots_d,
		"gates": puz.get("gates", {}),
		"blooms": blooms_d,
		"light_streams": puz.get("light_streams", []),
		"players": sim.state.players,
		"segments": sim.state.segments,
	}
	var payload := var_to_bytes(delta)
	for peer in _peers:
		if peer.id > 0 and peer.closing == 0 and peer.socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
			if peer.socket.get_current_outbound_buffered_amount() < MAX_FRAME:
				peer.socket.put_packet(payload)


func _drop(peer: Peer, reason: String) -> void:
	if peer.closing > 0:
		return
	peer.closing = Time.get_ticks_msec() + 1
	if peer.socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
		peer.socket.close(4000, reason)
	if peer.id > 0:
		sim.remove_player(peer.id)
		_commands.erase(peer.id)


func _rotate_puzzle(reason: String) -> void:
	var old_puz: Dictionary = sim.state.puzzle
	last_finished_replay = recorder.finish(reason, old_puz, current_peak)
	if auto_render_replays and not last_finished_replay.is_empty():
		_spawn_replay_render(last_finished_replay)

	if current_peak > 0:
		history_peaks.append(current_peak)
		if history_peaks.size() > 24:
			history_peaks.pop_front()

	var next_peak := _compute_next_peak()
	_start_new_puzzle(puzzle_id + 1, next_peak)
	_broadcast_full()


func _compute_next_peak() -> int:
	if current_peak >= 2:
		return clampi(current_peak, 2, MAX_PLAYERS)
	if not history_peaks.is_empty():
		var best := 0
		for v in history_peaks:
			best = maxi(best, v)
		if best >= 2:
			return clampi(best, 2, MAX_PLAYERS)
	return default_peak


func _start_new_puzzle(next_id: int, target_peak: int) -> void:
	puzzle_id = next_id
	current_peak = sim.state.players.size()
	_solved_recorded = false
	sim.start_puzzle(puzzle_id, target_peak, 0, puzzle_duration)
	recorder.begin(data_dir, sim.state.puzzle)
	_save_state()


func _spawn_replay_render(jsonl_path: String) -> void:
	var out_mp4 := jsonl_path.get_basename() + ".mp4"
	var script := ProjectSettings.globalize_path("res://tools/render_replay.py")
	if FileAccess.file_exists(script):
		OS.create_process("python3", [script, jsonl_path, "--out", out_mp4], false)


func _state_path() -> String:
	return data_dir.path_join("state.json") if not data_dir.is_empty() else ""


func _save_state() -> void:
	var path := _state_path()
	if path.is_empty() or not sim.state.has("puzzle"):
		return
	var puz: Dictionary = sim.state.puzzle
	var relics_saved: Array = []
	for r: Dictionary in puz.get("relics", []):
		relics_saved.append({
			"id": r.id,
			"pos": [r.pos.x, r.pos.y],
			"angle": float(r.angle),
			"locked": bool(r.get("locked", false)),
		})
	var slots_saved := {}
	for sl: Dictionary in puz.get("slots", []):
		slots_saved[sl.id] = bool(sl.get("locked", false))
	var gates_saved := {}
	for gid in puz.get("gates", {}):
		gates_saved[gid] = bool(puz.gates[gid].get("open", false))
	var snapshot := {
		"puzzle_id": puzzle_id,
		"seed": int(puz.seed),
		"peak_players": int(puz.peak_players),
		"duration": float(puz.duration),
		"elapsed": float(puz.elapsed),
		"solved": bool(puz.solved),
		"reset_timer": float(puz.reset_timer),
		"current_peak": current_peak,
		"history_peaks": history_peaks,
		"relics": relics_saved,
		"slots": slots_saved,
		"gates": gates_saved,
	}
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(snapshot, "\t"))
		f.close()


func _load_state() -> bool:
	var path := _state_path()
	if path.is_empty() or not FileAccess.file_exists(path):
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if not parsed is Dictionary:
		return false
	var d: Dictionary = parsed
	puzzle_id = int(d.get("puzzle_id", 1))
	var target_peak := int(d.get("peak_players", default_peak))
	var seed_val := int(d.get("seed", 0))
	var dur := float(d.get("duration", puzzle_duration))
	current_peak = int(d.get("current_peak", 0))
	history_peaks.clear()
	for v in d.get("history_peaks", []):
		history_peaks.append(int(v))
	sim.start_puzzle(puzzle_id, target_peak, seed_val, dur)
	var puz: Dictionary = sim.state.puzzle
	puz.elapsed = float(d.get("elapsed", 0.0))
	puz.solved = bool(d.get("solved", false))
	puz.reset_timer = float(d.get("reset_timer", 0.0))
	_solved_recorded = puz.solved
	for rs in d.get("relics", []):
		if rs is Dictionary:
			var r := Puzzle.find_relic(puz, String(rs.get("id", "")))
			if not r.is_empty():
				var rp: Array = rs.get("pos", [])
				if rp.size() == 2:
					r.pos = Vector2(float(rp[0]), float(rp[1]))
				r.angle = float(rs.get("angle", r.angle))
				r.locked = bool(rs.get("locked", false))
	var slots_saved: Dictionary = d.get("slots", {})
	for sl: Dictionary in puz.get("slots", []):
		if slots_saved.has(sl.id):
			sl.locked = bool(slots_saved[sl.id])
	var gates_saved: Dictionary = d.get("gates", {})
	for gid in gates_saved:
		if puz.gates.has(gid):
			puz.gates[gid].open = bool(gates_saved[gid])
			puz.gates[gid].progress = 1.0 if puz.gates[gid].open else 0.0
	recorder.begin(data_dir, puz)
	return true
