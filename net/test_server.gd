extends SceneTree
## End-to-end test for the dedicated PondServer, Session pond protocol,
## role balancing, puzzle rotation, persistence, and JSONL replay recording.
## Run with: godot --headless --script res://net/test_server.gd
const PondServer = preload("res://net/pond_server.gd")
const Session = preload("res://net/session.gd")

var errors := 0


func _initialize() -> void:
	var tmp_dir := "/tmp/siphonophore_server_test_%d" % Time.get_ticks_msec()
	var server := PondServer.new()
	var err := server.start(0, "127.0.0.1", tmp_dir, 600.0, 6)
	_check(err == OK, "Server failed to listen: %s" % err)
	var url := "ws://127.0.0.1:%d" % server.get_local_port()

	# Connect 6 clients using real Session instances.
	var clients: Array = []
	var full_counts: Array[int] = []
	var delta_counts: Array[int] = []
	for i in 6:
		var s := Session.new()
		root.add_child(s)
		full_counts.append(0)
		delta_counts.append(0)
		var idx := i
		s.pond_packet_received.connect(
			func(pkt: Dictionary):
				if pkt.get("kind") == "full":
					full_counts[idx] += 1
				elif pkt.get("kind") == "delta":
					delta_counts[idx] += 1
		)
		s.join_pond(url)
		clients.append(s)

	# Pump network + sim until all 6 connect and get their initial full snapshot.
	for _t in 180:
		server.poll_network()
		for c in clients:
			c._process(1.0 / 60.0)
		server.step_tick(1.0 / 60.0)
		OS.delay_msec(2)
		var all_ready := true
		for i in 6:
			if clients[i].role != "pond" or full_counts[i] < 1:
				all_ready = false
				break
		if all_ready:
			break

	_check(server.player_count() == 6, "Expected 6 connected players, got %d" % server.player_count())
	_check(server.current_peak == 6, "Expected current_peak == 6, got %d" % server.current_peak)

	var surges := 0
	var flares := 0
	var siphons := 0
	for c in clients:
		_check(c.role == "pond", "Client should be in pond role, got %s" % c.role)
		if c.player_role == "flare":
			flares += 1
		elif c.player_role == "siphon":
			siphons += 1
		else:
			surges += 1
	_check(surges == 3 and flares == 2 and siphons == 1, "Expected 3 surges + 2 flares + 1 siphon, got %d/%d/%d" % [surges, flares, siphons])

	# Move all surges near the Grand Relic and push right while flashing.
	var grand: Dictionary = server.sim.state.puzzle.piece
	grand.angle = 0.0
	var start_x: float = grand.pos.x
	for id in server.sim.state.players:
		var p: Dictionary = server.sim.state.players[id]
		if p.role == "surge":
			p.pos = grand.pos + Vector2(-90.0, 0.0)

	var cmd := {
		"move": Vector2.RIGHT,
		"aim": Vector2.ZERO,
		"down": false,
		"press": 0,
		"target": 0,
		"signal_on": true,
		"flash": 1,
		"depth": 0,
		"recall": 0,
	}
	for _t in 100:
		server.poll_network()
		for c in clients:
			c.send_input(cmd)
			c._process(1.0 / 60.0)
		server.step_tick(1.0 / 60.0)
		OS.delay_msec(1)

	var moved: float = server.sim.state.puzzle.piece.pos.x - start_x
	_check(moved > 25.0, "Swarm pushing over WebSockets should move T-shape, moved=%.2f" % moved)
	for i in 6:
		_check(delta_counts[i] > 5, "Client %d should receive delta snapshots, got %d" % [i, delta_counts[i]])

	# Disconnect 1 client and verify pond survives cleanly with 5.
	clients[5].leave()
	for _t in 30:
		server.poll_network()
		for c in clients:
			c._process(1.0 / 60.0)
		OS.delay_msec(1)
	_check(server.player_count() == 5, "Expected 5 players after disconnect, got %d" % server.player_count())

	# Trigger puzzle solve by seating Grand Relic in Central Grand Socket (pos + angle).
	var puz: Dictionary = server.sim.state.puzzle
	puz.piece.pos = puz.slots[0].pos
	puz.piece.angle = puz.slots[0].angle
	puz.piece.vel = Vector2.ZERO
	for _t in 100:
		server.step_tick(1.0 / 60.0)
	_check(puz.solved == true, "Puzzle should be marked solved")
	puz.reset_timer = 0.0
	server.step_tick(1.0 / 60.0)
	_check(server.puzzle_id == 2, "Server should rotate to puzzle #2, got #%d" % server.puzzle_id)
	_check(server.sim.state.puzzle.peak_players == 6, "Puzzle #2 should scale to observed peak 6")
	_check(FileAccess.file_exists(server.last_finished_replay), "Replay JSONL should exist at %s" % server.last_finished_replay)

	# Verify replay JSONL contents (header + frames + end).
	var rf := FileAccess.open(server.last_finished_replay, FileAccess.READ)
	var lines := rf.get_as_text().strip_edges().split("\n")
	rf.close()
	_check(lines.size() >= 4, "Replay should have header, frames, and footer; got %d lines" % lines.size())
	var first_obj: Dictionary = JSON.parse_string(lines[0])
	var last_obj: Dictionary = JSON.parse_string(lines[lines.size() - 1])
	_check(first_obj.get("type") == "header", "First replay line must be header")
	_check(last_obj.get("type") == "end" and last_obj.get("solved") == true, "Last replay line must be solved end")

	# Persist and reload into a brand-new PondServer instance.
	var replay_path := server.last_finished_replay
	server.shutdown()
	var server2 := PondServer.new()
	_check(server2.start(0, "127.0.0.1", tmp_dir, 600.0, 6) == OK, "Second server failed to start")
	_check(server2.puzzle_id == 2, "Reloaded server should resume puzzle #2, got #%d" % server2.puzzle_id)
	server2.shutdown()

	print("REPLAY_PATH=%s" % replay_path)
	print("Server checks complete, %d failures" % errors)
	quit(1 if errors else 0)


func _check(ok: bool, msg: String) -> void:
	if not ok:
		errors += 1
		push_error(msg)
