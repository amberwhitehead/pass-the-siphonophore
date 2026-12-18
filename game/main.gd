extends Node
## Local and host use identical fixed-step rules. Guests transmit intents only.
const Pond = preload("res://sim/pond.gd")
const Session = preload("res://net/session.gd")
const Habitat = preload("res://art/habitat.gd")
const Hud = preload("res://ui/hud.gd")
const Choir = preload("res://audio/choir.gd")
var session
var sim
var view
var hud
var choir
var commands: Dictionary = {}
var control: Dictionary
var incoming: Dictionary = {}
var incoming_age := 0.0
var recent: Dictionary = {}
var tick := 0
var started := false
var local_relay


func _ready():
	var args := OS.get_cmdline_user_args()
	if (args.has("--relay") or args.has("--serve") or args.has("--server")) and not OS.has_feature("web"):
		set_process(false)
		set_physics_process(false)
		set_process_input(false)
		if args.has("--serve"):
			add_child(preload("res://net/web_service.gd").new())
			if DisplayServer.get_name() != "headless":
				add_child(preload("res://net/launcher.gd").new())
		if args.has("--server"):
			add_child(preload("res://net/server_service.gd").new())
		else:
			add_child(preload("res://net/relay_service.gd").new())
		return
	session = Session.new()
	add_child(session)
	_reset()
	session.reset_session.connect(_reset)
	session.player_joined.connect(func(id): sim.add_player(id))
	session.player_left.connect(
		func(id):
			sim.remove_player(id)
			commands.erase(id)
	)
	session.input_received.connect(func(id, c): commands[id] = c)
	session.state_received.connect(_receive)
	session.pond_packet_received.connect(_receive_pond)
	view = Habitat.new()
	add_child(view)
	choir = Choir.new()
	add_child(choir)
	hud = Hud.new()
	hud.game = self
	add_child(hud)
	started = true
	if OS.has_feature("web"):
		session.join_pond(Session.default_pond_url())


func host_room(url: String):
	# Desktop hosts can start a private relay when the launcher isn't running.
	if not OS.has_feature("web") and url == Session.DEFAULT_URL and not local_relay:
		var relay = preload("res://net/room_relay.gd").new()
		if relay.listen(9080) == OK:
			local_relay = relay
	session.host_room(url)


func _reset():
	sim = Pond.new()
	sim.start_puzzle(1, 6)
	sim.add_player(1)
	commands = {}
	control = {
		"move": Vector2.ZERO,
		"aim": Vector2.ZERO,
		"down": false,
		"press": 0,
		"target": 0,
		"signal_on": false,
		"flash": 0,
		"depth": 0,
		"recall": 0,
		"link": 0,
		"respawn": 0,
	}
	incoming = {}
	incoming_age = 0.0
	recent = {}


func _receive(s: Dictionary):
	if not s.has("players") or not s.players.has(session.local_id):
		return
	if incoming.is_empty():
		sim.state = s.duplicate(true)
		recent = {}
	incoming = s
	incoming_age = 0.0


func _receive_pond(pkt: Dictionary):
	var kind: String = pkt.get("kind", "")
	if kind == "full":
		var s: Dictionary = pkt.get("state", {})
		if not s.has("players") or not s.players.has(session.local_id):
			return
		sim.state = s.duplicate(true)
		sim.previous = {}
		for id in sim.state.players:
			sim.previous[id] = {
				"press": control.press if id == session.local_id else 0,
				"depth": control.depth if id == session.local_id else 0,
				"flash": control.flash if id == session.local_id else 0,
				"recall": control.recall if id == session.local_id else 0,
				"link": control.link if id == session.local_id else 0,
				"respawn": control.respawn if id == session.local_id else 0,
			}
		incoming = s.duplicate(true)
		incoming_age = 0.0
		recent = {}
	elif kind == "delta":
		if incoming.is_empty() or not incoming.has("puzzle"):
			return
		var players: Dictionary = pkt.get("players", {})
		if not players.has(session.local_id):
			return
		incoming.time = pkt.time
		incoming.players = players
		incoming.segments = pkt.segments
		var puz: Dictionary = incoming.puzzle
		puz.elapsed = pkt.elapsed
		puz.duration = pkt.duration
		puz.solved = pkt.solved
		puz.solve_hold = pkt.solve_hold
		puz.reset_timer = pkt.reset_timer
		puz.peak_players = pkt.peak_players
		puz.gates = pkt.get("gates", puz.gates)
		puz.light_streams = pkt.get("light_streams", [])
		for rd: Dictionary in pkt.get("relics", []):
			for r: Dictionary in puz.relics:
				if r.id == rd.id:
					r.pos = rd.pos
					r.angle = rd.angle
					r.vel = rd.vel
					r.ang_vel = rd.ang_vel
					r.locked = rd.locked
					r.push_energy = rd.push_energy
					r.push_point = rd.push_point
					break
		for sd: Dictionary in pkt.get("slots", []):
			for sl: Dictionary in puz.slots:
				if sl.id == sd.id:
					sl.hold = sd.hold
					sl.locked = sd.locked
					break
		for bd: Dictionary in pkt.get("blooms", []):
			for bl: Dictionary in puz.blooms:
				if bl.id == bd.id:
					bl.pos = bd.pos
					bl.charge = bd.charge
					break
		incoming_age = 0.0


func _smooth_guest(dt: float, predicted_local: bool = false):
	if incoming.is_empty():
		return
	incoming_age = minf(incoming_age + dt, 0.18)
	var lead := minf(incoming_age, 0.15)
	var s: Dictionary = sim.state
	var remote_w := 1.0 - exp(-dt * 16.0)
	var local_w := 1.0 - exp(-dt * 9.0)
	var me: int = session.local_id

	for group in ["players", "segments"]:
		for id in s[group].keys():
			if not incoming[group].has(id):
				s[group].erase(id)
				if group == "players":
					sim.previous.erase(id)
		for id in incoming[group]:
			var next: Dictionary = incoming[group][id]
			if group == "players" and not sim.previous.has(id):
				sim.previous[id] = {}
			if predicted_local and group == "players" and id == me and s.players.has(me):
				# Reconcile predicted local swimmer gently toward dead-reckoned server truth.
				var cur: Dictionary = s.players[me]
				var auth_pos: Vector2 = next.pos + next.vel * minf(lead, 0.10)
				var err: float = cur.pos.distance_to(auth_pos)
				if err > 180.0:
					cur.pos = auth_pos
					cur.vel = next.vel
				elif err > 4.0:
					cur.pos = cur.pos.lerp(auth_pos, local_w)
					cur.vel = cur.vel.lerp(next.vel, 1.0 - exp(-dt * 6.0))
				cur.role = next.get("role", cur.get("role", "surge"))
				cur.light = lerpf(float(cur.get("light", 100.0)), float(next.get("light", 100.0)), local_w)
				cur.max_light = next.get("max_light", cur.get("max_light", 100.0))
				cur.dormant = next.get("dormant", false)
				cur.link_kind = next.get("link_kind", "")
				cur.link_target = next.get("link_target", null)
				cur.link_local = next.get("link_local", Vector2.ZERO)
				cur.tail = next.tail.duplicate()
				cur.held = next.held
				cur.z = next.z
				continue
			var old: Dictionary = s[group].get(id, next)
			var target_pos: Vector2 = next.pos + next.vel * lead
			var pose := next.duplicate(true)
			if old.pos.distance_to(target_pos) > 320.0:
				pose.pos = target_pos
			else:
				pose.pos = old.pos.lerp(target_pos, remote_w)
			pose.phase = lerpf(old.phase, next.phase, remote_w)
			pose.squeeze = old.squeeze.lerp(next.squeeze, remote_w)
			pose.dir = Vector2.from_angle(lerp_angle(old.dir.angle(), next.dir.angle(), remote_w))
			s[group][id] = pose

	if incoming.has("puzzle") and s.has("puzzle"):
		var pw := 1.0 - exp(-dt * 14.0)
		var sp: Dictionary = s.puzzle
		var ip: Dictionary = incoming.puzzle
		sp.elapsed = ip.elapsed
		sp.duration = ip.duration
		sp.solved = ip.solved
		sp.solve_hold = ip.solve_hold
		sp.reset_timer = ip.reset_timer
		sp.peak_players = ip.peak_players
		sp.gates = ip.gates.duplicate(true)
		sp.light_streams = ip.get("light_streams", [])
		for i in mini(sp.relics.size(), ip.relics.size()):
			var sr: Dictionary = sp.relics[i]
			var ir: Dictionary = ip.relics[i]
			sr.locked = ir.locked
			var target_p: Vector2 = ir.pos + ir.vel * lead
			var target_a: float = wrapf(float(ir.angle) + float(ir.ang_vel) * lead, -PI, PI)
			if sr.pos.distance_to(target_p) > 320.0:
				sr.pos = target_p
				sr.angle = target_a
			else:
				sr.pos = sr.pos.lerp(target_p, pw)
				sr.angle = lerp_angle(float(sr.angle), target_a, pw)
			sr.vel = sr.vel.lerp(ir.vel, pw)
			sr.ang_vel = lerpf(float(sr.ang_vel), float(ir.ang_vel), pw)
			sr.push_energy = lerpf(float(sr.get("push_energy", 0.0)), float(ir.get("push_energy", 0.0)), pw)
			sr.push_point = ir.get("push_point", sr.pos)
		for i in mini(sp.slots.size(), ip.slots.size()):
			sp.slots[i].hold = ip.slots[i].hold
			sp.slots[i].locked = ip.slots[i].locked
		for i in mini(sp.blooms.size(), ip.blooms.size()):
			sp.blooms[i].pos = sp.blooms[i].pos.lerp(ip.blooms[i].pos, pw)
			sp.blooms[i].charge = lerpf(float(sp.blooms[i].charge), float(ip.blooms[i].charge), pw)
		if not sp.relics.is_empty():
			sp.piece = sp.relics[0]
	for key in incoming:
		if key not in ["players", "segments", "puzzle"]:
			s[key] = incoming[key]


func _pick(pt: Vector2) -> int:
	var s: Dictionary = sim.state
	var me: int = session.local_id
	if not s.players.has(me):
		return 0
	var p: Dictionary = s.players[me]
	var best := 50.
	var choice := 0
	for i in s.segments:
		var b: Dictionary = s.segments[i]
		if b.z != p.z or (b.owner != 0 and b.owner != me) or (b.holder != 0 and b.holder != me):
			continue
		if b.pos.distance_to(p.pos) > 465.:
			continue
		var distance: float = pt.distance_to(b.pos)
		if distance < best:
			choice = i
			best = distance
	return choice


func _notification(what: int):
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and started:
		control.down = false


func _input(e: InputEvent):
	if not started:
		return
	if e is InputEventMouseButton or e is InputEventKey:
		if e.is_pressed():
			choir.start()
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and not e.pressed:
		control.down = false
	if e is InputEventKey and e.pressed and not e.echo:
		if e.keycode == KEY_ESCAPE or (hud.panel == "help" and e.keycode in [KEY_H, KEY_F1]):
			hud.show_panel("help" if hud.panel == "" else "")
			return
		if hud.panel != "":
			return
		match e.keycode:
			KEY_F3:
				view.puzzle_view.debug_shapes = not view.puzzle_view.debug_shapes
			KEY_E:
				control.link += 1
			KEY_BACKSPACE:
				control.respawn += 1
			KEY_TAB:
				if session.role == "solo" and sim.state.players.has(1):
					var p: Dictionary = sim.state.players[1]
					var cur_r: String = p.get("role", "surge")
					var next_r := "flare" if cur_r == "surge" else ("siphon" if cur_r == "flare" else "surge")
					p.role = next_r
					p.max_light = Pond.Puzzle.max_light_for(next_r)
					p.light = p.max_light
					p.dormant = false
			KEY_R:
				control.recall += 1
			KEY_SPACE:
				control.flash += 1
			KEY_H, KEY_F1:
				hud.show_panel("help")
			KEY_M:
				hud.toggle_sound()
	if e is InputEventMouseButton and e.pressed and hud.panel == "":
		if hud.hit_ui(e.position):
			return
		match e.button_index:
			MOUSE_BUTTON_LEFT:
				control.target = _pick(view.world(e.position))
				control.press += 1
				control.down = true


func _physics_process(dt: float):
	if not started:
		return
	tick += 1
	control.aim = view.world(get_viewport().get_mouse_position())
	if hud.panel == "":
		control.move = (
			Vector2(
				(
					float(Input.is_physical_key_pressed(KEY_D))
					- float(Input.is_physical_key_pressed(KEY_A))
				),
				float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
			)
			. normalized()
		)
		control.signal_on = Input.is_key_pressed(KEY_SPACE)
	else:
		control.move = Vector2.ZERO
		control.signal_on = false
		control.down = false
	if session.role == "pond":
		session.send_input(control)
		if not incoming.is_empty() and sim.state.players.has(session.local_id):
			sim.step(dt, {session.local_id: control})
		_smooth_guest(dt, true)
	elif session.role == "guest":
		session.send_input(control)
		_smooth_guest(dt, false)
	else:
		commands[1] = control
		sim.step(dt, commands)
		if sim.state.has("puzzle"):
			var puz: Dictionary = sim.state.puzzle
			if puz.solved and puz.reset_timer <= 0.0:
				sim.start_puzzle(int(puz.id) + 1, 6)
		if session.role == "host" and tick % 2 == 0:
			session.send_state(sim.state)


func _process(dt: float):
	if not started:
		return
	if local_relay:
		local_relay.poll()
	var s: Dictionary = sim.state
	if not s.players.has(session.local_id):
		return
	var pointer := get_viewport().get_mouse_position()
	view.hover = _pick(view.world(pointer)) if hud.panel == "" and not hud.hit_ui(pointer) else 0
	Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if view.hover else Input.CURSOR_ARROW)
	view.inspecting = hud.panel == "" and Input.is_physical_key_pressed(KEY_SHIFT)
	view.present(s, session.local_id, dt)
	hud.refresh(s, session.local_id)
	_audio(s, s.players[session.local_id])


func _audio(s: Dictionary, p: Dictionary):
	var now := {"tail": p.tail.size(), "depth": p.z, "pulse": p.pulse, "whistle": p.whistle}
	if recent:
		if recent.depth != now.depth:
			choir.play("depth")
		for k in ["whistle", "pulse"]:
			if now[k] > recent[k]:
				choir.play(k)
		if recent.tail != now.tail:
			choir.play("join" if now.tail > recent.tail else "detach")
	for i in s.segments:
		now[i] = s.segments[i].on
		if recent.has(i) and now[i] != recent[i]:
			choir.play("toggle")
	recent = now
