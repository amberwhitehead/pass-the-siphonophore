extends Node2D
## Renders Boids Ostracod Blooms, organic linking filaments, flowing light transfer streams,
## subtle Surge directional Flare beacons, and F3 debug collision outlines.
## Role shrines, caustic pings, glow clouds, flora, walls, slots, and relics are all
## rendered as 3D optical shaders / sprites in art/habitat.gd (zero jarring flat circles!).
const Puzzle = preload("res://sim/puzzle.gd")
const Pond = preload("res://sim/pond.gd")
const Boids = preload("boids.gd")

const FLARE_PING := Color("ffd96a")
const SURGE_PING := Color("5ef2e6")
const SIPHON_COL := Color("5effa8")

var view
var boids := Boids.new()
var _last_flocks := {}
var debug_shapes := false


func _ready() -> void:
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	material = mat


func present(stage, dt: float = 0.016) -> void:
	view = stage
	if view != null and view.state.has("puzzle"):
		_last_flocks = boids.step_and_get(view.state.puzzle.get("blooms", []), view.state.players, dt)
	queue_redraw()


func _draw() -> void:
	if view == null or not view.state.has("puzzle"):
		return
	var puz: Dictionary = view.state.puzzle
	if puz.is_empty():
		return

	var zoom: float = view.zoom
	var clock: float = float(view.state.get("time", 0.0))
	var me: Dictionary = view.state.players.get(view.who, {})
	var me_is_surge: bool = me.get("role", Puzzle.ROLE_SURGE) == Puzzle.ROLE_SURGE
	var me_pos: Vector2 = me.get("pos", Vector2.ZERO)

	# 1. Living Boids Ostracod Blooms (darting bioluminescent micro-crustaceans with wake scatter!)
	for bloom: Dictionary in puz.get("blooms", []):
		var charge: float = float(bloom.get("charge", 1.0))
		if charge <= 0.03:
			continue
		var flock: Array = _last_flocks.get(int(bloom.id), [])
		var count := mini(flock.size(), maxi(3, int(round(float(flock.size()) * clampf(charge, 0.15, 1.0)))))
		for i in count:
			var b = flock[i]
			var bs: Vector2 = view.screen(b.pos)
			var tail_s: Vector2 = view.screen(b.pos - b.vel.normalized() * (14.0 + b.vel.length() * 0.08))
			var tw := 0.55 + 0.45 * sin(clock * 5.0 + b.phase)
			var col := FLARE_PING if b.golden else SURGE_PING
			draw_line(bs, tail_s, Color(col, 0.36 * charge * tw), maxf(1.2, 2.2 * zoom), true)
			draw_circle(bs, maxf(1.8, b.size * zoom), Color(col, 0.72 * charge * tw))
			draw_circle(bs, maxf(4.0, b.size * 2.4 * zoom), Color(col, 0.14 * charge * tw))

	# 2. Universal Player & Relic Linking Filaments (composite siphonophores!)
	for id in view.state.players:
		var pl: Dictionary = view.state.players[id]
		var lk: String = pl.get("link_kind", "")
		if lk.is_empty():
			continue
		var a_s: Vector2 = view.screen(pl.pos)
		var b_world := Vector2.ZERO
		var valid := false
		if lk == "player":
			var tid := int(pl.get("link_target", 0))
			if view.state.players.has(tid):
				b_world = view.state.players[tid].pos
				valid = true
		elif lk == "relic":
			var relic := Puzzle.find_relic(puz, String(pl.get("link_target", "")))
			if not relic.is_empty():
				var loc: Vector2 = pl.get("link_local", Vector2.ZERO)
				var ang: float = float(relic.angle)
				b_world = relic.pos + Vector2(loc.x * cos(ang) - loc.y * sin(ang), loc.x * sin(ang) + loc.y * cos(ang))
				valid = true
		if valid:
			var b_s: Vector2 = view.screen(b_world)
			var seg := b_s - a_s
			var seg_len := seg.length()
			if seg_len > 28.0:
				var dir := seg / seg_len
				var trim_a := minf(36.0 * zoom, seg_len * 0.4)
				var trim_b := minf(36.0 * zoom if lk == "player" else 6.0 * zoom, seg_len * 0.4)
				var p0 := a_s + dir * trim_a
				var p1 := b_s - dir * trim_b
				var l_col := _role_color(String(pl.get("role", "surge")))
				var mid := (p0 + p1) * 0.5
				var sway := Vector2(-dir.y, dir.x) * sin(clock * 3.0 + float(id)) * minf(10.0, seg_len * 0.06)
				var pts := PackedVector2Array([p0, mid + sway, p1])
				draw_polyline(pts, Color(l_col, 0.18), maxf(6.0, 12.0 * zoom), true)
				draw_polyline(pts, Color(l_col, 0.56), maxf(2.0, 3.5 * zoom), true)

	# 3. Active Siphon & Linked-Chain Light Transfer Streams
	for stream: Dictionary in puz.get("light_streams", []):
		var fa: Vector2 = view.screen(stream.from)
		var fb: Vector2 = view.screen(stream.to)
		var str_v: float = float(stream.get("strength", 0.6))
		draw_line(fa, fb, Color(SIPHON_COL, 0.18 * str_v), maxf(4.0, 9.0 * zoom), true)
		for k in 4:
			var prog := fposmod(clock * 1.7 + float(k) / 4.0, 1.0)
			var pt := fa.lerp(fb, prog)
			draw_circle(pt, maxf(3.0, 6.0 * zoom), Color(SIPHON_COL, 0.65 * str_v))

	# 4. Soft Surge edge-of-vision Flare shimmer when a Flare pings in the dark
	for id in view.state.players:
		var pl: Dictionary = view.state.players[id]
		var role: String = pl.get("role", Puzzle.ROLE_SURGE)
		var dormant: bool = pl.get("dormant", false)
		if dormant:
			var flick := maxf(0.0, sin(clock * 3.5 + float(id)))
			var ps: Vector2 = view.screen(pl.pos)
			draw_circle(ps, (34.0 + 18.0 * flick) * zoom, Color(Color("ff6b6b"), 0.16 * flick))
		elif me_is_surge and role == Puzzle.ROLE_FLARE and id != view.who:
			var g: float = float(pl.glow)
			var age: float = float(pl.get("ping_age", Pond.PING_LIFETIME))
			if g > 0.15 or age < Pond.PING_LIFETIME:
				var delta: Vector2 = pl.pos - me_pos
				var dist := delta.length()
				if dist > 260.0:
					var dir := delta / dist
					var strength := maxf(g, 1.0 - clampf(age / Pond.PING_LIFETIME, 0.0, 1.0))
					var beacon_s: Vector2 = view.screen(me_pos + dir * 255.0)
					draw_circle(beacon_s, (42.0 + 18.0 * strength) * zoom, Color(FLARE_PING, 0.12 * strength))
					draw_circle(beacon_s, (14.0 + 8.0 * strength) * zoom, Color(FLARE_PING, 0.36 * strength))

	if debug_shapes:
		_draw_debug(puz, zoom)


static func _role_color(role: String) -> Color:
	if role == Puzzle.ROLE_FLARE:
		return FLARE_PING
	if role == Puzzle.ROLE_SIPHON:
		return SIPHON_COL
	return SURGE_PING


func _draw_debug(puz: Dictionary, zoom: float) -> void:
	for piece: Dictionary in puz.get("relics", []):
		var cap_r: float = float(piece.get("radius", 30.0)) * zoom
		for c: Vector4 in Puzzle.world_capsules(piece):
			var a: Vector2 = view.screen(Vector2(c.x, c.y))
			var b: Vector2 = view.screen(Vector2(c.z, c.w))
			var delta := b - a
			var length := delta.length()
			if length > 0.5:
				var n := Vector2(-delta.y, delta.x) / length * cap_r
				draw_line(a + n, b + n, Color(0.25, 1.0, 0.45, 0.9), 2.0, true)
				draw_line(a - n, b - n, Color(0.25, 1.0, 0.45, 0.9), 2.0, true)
			draw_arc(a, cap_r, 0.0, TAU, 24, Color(0.25, 1.0, 0.45, 0.9), 2.0, true)
			draw_arc(b, cap_r, 0.0, TAU, 24, Color(0.25, 1.0, 0.45, 0.9), 2.0, true)

	var def_wr: float = float(puz.get("wall_radius", 44.0))
	for w in puz.walls:
		var wa: Vector2 = w.a if w is Dictionary else Vector2(w.x, w.y)
		var wb: Vector2 = w.b if w is Dictionary else Vector2(w.z, w.w)
		var wr: float = (float(w.get("r", def_wr)) if w is Dictionary else def_wr) * zoom
		var a: Vector2 = view.screen(wa)
		var b: Vector2 = view.screen(wb)
		var delta := b - a
		var length := delta.length()
		if length > 0.5:
			var n := Vector2(-delta.y, delta.x) / length * wr
			draw_line(a + n, b + n, Color(1.0, 0.3, 0.9, 0.75), 1.5, true)
			draw_line(a - n, b - n, Color(1.0, 0.3, 0.9, 0.75), 1.5, true)
		draw_arc(a, wr, 0.0, TAU, 20, Color(1.0, 0.3, 0.9, 0.75), 1.5, true)
		draw_arc(b, wr, 0.0, TAU, 20, Color(1.0, 0.3, 0.9, 0.75), 1.5, true)

	for pl: Dictionary in view.state.players.values():
		draw_arc(view.screen(pl.pos), 35.0 * zoom, 0.0, TAU, 24, Color(0.3, 0.95, 1.0, 0.8), 1.5, true)
