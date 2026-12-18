extends Node3D
## Orthographic stage. Logical world Y runs down toward the seabed.
## Each cell surface is lit in camera space while its contents circulate.
const Segments = preload("res://sim/segments.gd")
const Puzzle = preload("res://sim/puzzle.gd")
const PALETTE = [
	Color("20e2dc"), Color("fb697a"), Color("8d96ff"), Color("aff378"), Color("fba86f"), Color("ec7cff")
]
const FLARE_TINT = Color("ffd25a")
const SIPHON_TINT = Color("5effa8")
const LANTERN = Color("ff9b19")
const ECHO = Color("ac64ff")
const TISSUE = preload("tissue.png")
const BENTHIC = preload("colony.gdshader")
const RELIC_SHADER = preload("relic.gdshader")
const SLOT_SHADER = preload("slot.gdshader")
const FLORA_SHADER = preload("flora.gdshader")
const PING_SHADER = preload("ping.gdshader")
const FLORA_TEX = {
	"sea_fan": preload("flora/sea_fan.webp"),
	"kelp": preload("flora/kelp.webp"),
	"anemone": preload("flora/anemone.webp"),
	"tube_sponge": preload("flora/tube_sponge.webp"),
	"brain_coral": preload("flora/brain_coral.webp"),
	"feather_star": preload("flora/feather_star.webp"),
	"vent": preload("flora/vent.webp"),
	"reef_shelf": preload("flora/reef_shelf.webp"),
	"plankton_prop": preload("flora/plankton_prop.webp"),
	"bud_surge": preload("flora/bud_surge.webp"),
	"bud_flare": preload("flora/bud_flare.webp"),
	"bud_siphon": preload("flora/bud_siphon.webp"),
}
var camera := Camera3D.new()
var bed := MeshInstance3D.new()
var flora_pool: Array[MeshInstance3D] = []
var slot_pool: Array[MeshInstance3D] = []
var relic_pool: Array[MeshInstance3D] = []
var ping_pool: Array[MeshInstance3D] = []
var plankton_offsets: Dictionary = {}
var active_pings: Array = []
var _prev_ping_age: Dictionary = {}
var ocean := ShaderMaterial.new()
var pool: Array[MeshInstance3D] = []
var used := 0
var center := Vector2(-270, 62)
var focus := 1.0
var zoom := 1.32
var inspecting := false
var closeup := 0.
var _travel := 0.
var _wide := 1.32
var _magnification := 4.38
var span := Vector2(1440, 900)
var current := preload("current.gd").new()
var drift := preload("drift.gd").new()
var puzzle_view := preload("puzzle_view.gd").new()
var cells := preload("cells.gd").new()
var hover := 0
var state := {}
var who := 1
var quad := QuadMesh.new()
var lens := ColorRect.new()
var plate := BackBufferCopy.new()
var optics := ShaderMaterial.new()
var lamp := Vector2.ZERO
var intensity := 0.
var tracking := Vector2.ZERO
var _loose_bias := Vector2.ZERO


func _ready():
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.position.z = 500
	camera.far = 2000
	add_child(camera)
	bed.mesh = quad
	ocean.shader = preload("ocean.gdshader")
	ocean.set_shader_parameter("reef", preload("abyss.webp"))
	ocean.set_shader_parameter("plankton", preload("plankton.webp"))
	ocean.set_shader_parameter("tissue", TISSUE)
	ocean.set_shader_parameter("currents", current.texture)
	bed.material_override = ocean
	add_child(bed)
	add_child(drift)
	add_child(puzzle_view)
	add_child(cells)
	# The focus pass needs a new mip pyramid after the glass is drawn.
	plate.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	add_child(plate)
	optics.shader = preload("lens.gdshader")
	lens.material = optics
	lens.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(lens)


func screen(pt: Vector2) -> Vector2:
	return (pt - center) * zoom + span * .5


func world(pt: Vector2) -> Vector2:
	return (pt - span * .5) / zoom + center


func _rock(at: Vector2, radius: float, dye: Color, spin: float, seed_value: float):
	var offset: Vector2 = (at - center).abs() - span * .5 / zoom
	if offset.x > 1.78 * radius or offset.y > radius * 1.78:
		return
	if used == pool.size():
		var next := MeshInstance3D.new()
		next.material_override = ShaderMaterial.new()
		next.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pool.append(next)
		add_child(next)
	var item := pool[used]
	var m: ShaderMaterial = item.material_override
	if m.shader != BENTHIC:
		m.shader = BENTHIC
		m.set_shader_parameter("tissue", TISSUE)
		item.mesh = quad
	item.visible = true
	item.position = Vector3(at.x, -at.y, 6. + used * .08)
	var size := radius * 2.56
	item.scale = Vector3(size, size, 1.)
	m.render_priority = mini(-40, used - 100) if state.has("puzzle") else mini(-1, used - 121)
	used += 1
	m.set_shader_parameter("angle", spin)
	m.set_shader_parameter("seed", seed_value)
	m.set_shader_parameter("pigment", dye)
	m.set_shader_parameter("radius", radius)
	m.set_shader_parameter("viewport_span", span / zoom)
	m.set_shader_parameter("defocus", minf(1., absf(.6 - focus) * .61))
	m.set_shader_parameter("source", (lamp - at) / radius)
	m.set_shader_parameter("radiance", intensity)


func _prepare(s: Dictionary, p: Dictionary, dt: float):
	span = get_viewport().get_visible_rect().size
	# Frame nearby loose cells when stationary. As the player swims away,
	# follow their velocity in any direction across the whole pond.
	tracking = tracking.lerp(p.vel, 1. - exp(-dt * 3.6))
	var speed := minf(1., tracking.length() / 320.)
	var drift_center := Vector2.ZERO
	var weight := 2.
	var grabbing := false
	for body in s.segments.values():
		if body.holder == who:
			grabbing = true
			break
		if body.owner or body.holder or body.z != p.z:
			continue
		var delta: Vector2 = body.pos - p.pos
		var influence := 1. - smoothstep(Segments.REACH * .62, Segments.REACH, delta.length())
		drift_center += delta * influence
		weight += influence
	# Keep the camera's framing offset fixed throughout a mouse press.
	# A camera move under a still cursor would turn a click into a drag.
	if not grabbing:
		_loose_bias = drift_center / weight * (1. - speed)
	var target: Vector2 = p.pos + tracking * .24 + _loose_bias
	# Ease into a close view of the whole attached chain. Stay focused
	# on the swimmer if a segment gets left behind or is being recalled.
	_travel = move_toward(_travel, 1. if inspecting else 0., dt * 1.55)
	closeup = smoothstep(0., 1., _travel)
	var base_wide := 1.37
	if s.has("puzzle"):
		var r: String = p.get("role", Puzzle.ROLE_SURGE)
		if r == Puzzle.ROLE_FLARE:
			base_wide = 0.56
		elif r == Puzzle.ROLE_SIPHON:
			base_wide = 1.04
		else:
			base_wide = 1.44
	_wide = lerpf(_wide, base_wide - .042 * speed, 1. - exp(-dt * 2.4))
	var frame := Rect2(p.pos, Vector2.ZERO)
	for id in p.tail:
		var relative: Vector2 = s.segments[id].pos - p.pos
		frame = frame.expand(p.pos + relative.limit_length(175.))
	var close_target := frame.get_center() + tracking * .069
	target = target.lerp(close_target, closeup)
	var fit := span / (frame.size + Vector2(157, 155))
	var magnification := minf(4.38, minf(fit.x, fit.y))
	# A detachment can shrink the framing bounds by two cells in one
	# tick. Pull out faster than we push in, and keep the scale continuous.
	var rate := 17. if magnification < _magnification else 6.8
	_magnification = lerpf(_magnification, magnification, 1. - exp(-dt * rate))
	zoom = lerpf(_wide, _magnification, closeup)
	var half := span * .5 / zoom
	if s.has("puzzle"):
		var b_min: Vector2 = s.puzzle.get("bounds_min", Vector2(-2800.0, -1800.0))
		var b_max: Vector2 = s.puzzle.get("bounds_max", Vector2(2800.0, 1800.0))
		var mid := (b_min + b_max) * 0.5
		var ext := (b_max - b_min) * 0.5 + Vector2(120.0, 120.0)
		var edge := Vector2(maxf(0.0, ext.x - half.x), maxf(0.0, ext.y - half.y))
		target = (target - mid).clamp(-edge, edge) + mid
	else:
		var edge: Vector2 = Vector2(maxf(0, 2250. - half.x), maxf(0, 810. - half.y))
		target = (target - Vector2(1125, 0)).clamp(-edge, edge) + Vector2(1125, 0)
	center = center.lerp(target, 1. - exp(-dt * lerpf(6.7, 12.5, closeup)))
	focus = lerpf(focus, p.z, 1. - exp(-dt * 7.7))
	camera.position = Vector3(center.x, -center.y, 500.)
	camera.size = span.y / zoom
	bed.position = Vector3(center.x, -center.y, 0.)
	bed.scale = Vector3(span.x / zoom + 3., span.y / zoom + 3., 1.)
	lamp = Vector2.ZERO
	intensity = 0.
	for b in s.segments.values():
		if b.kind == "lantern" and b.glow > intensity:
			lamp = b.pos
			intensity = b.glow
	ocean.set_shader_parameter("center", center)
	ocean.set_shader_parameter("span", span / zoom)
	ocean.set_shader_parameter("focus", focus)
	ocean.set_shader_parameter("lamp", lamp)
	ocean.set_shader_parameter("power", intensity)
	ocean.set_shader_parameter("glow_color", PALETTE[(who - 1) % 6])
	if s.has("puzzle"):
		var b_min: Vector2 = s.puzzle.get("bounds_min", Vector2(-2800.0, -1800.0))
		var b_max: Vector2 = s.puzzle.get("bounds_max", Vector2(2800.0, 1800.0))
		ocean.set_shader_parameter("world_bounds", Vector4(b_min.x, b_min.y, b_max.x, b_max.y))
		ocean.set_shader_parameter("modular_bg", 1.0)
		var suns := PackedVector4Array()
		for ls: Dictionary in s.puzzle.get("light_sources", []):
			if ls.kind == "sunlight" and suns.size() < 3:
				suns.append(Vector4(ls.pos.x, ls.pos.y, float(ls.radius) * 1.25, 1.0))
		if s.puzzle.has("hub") and suns.size() < 4:
			var h: Dictionary = s.puzzle.hub
			suns.append(Vector4(h.pos.x, h.pos.y, float(h.radius) * 1.15, 0.42))
		ocean.set_shader_parameter("sun_count", suns.size())
		suns.resize(4)
		ocean.set_shader_parameter("sun_zones", suns)
	else:
		ocean.set_shader_parameter("world_bounds", Vector4(-1050.0, -720.0, 3300.0, 720.0))
		ocean.set_shader_parameter("modular_bg", 0.0)
		ocean.set_shader_parameter("sun_count", 0)
	var tip: Vector2 = p.pos if p.tail.is_empty() else s.segments[p.tail.back()].pos
	ocean.set_shader_parameter("grab", Vector3(tip.x, tip.y, 1. if p.held else 0.))
	ocean.set_shader_parameter(
		"pulse", Vector4(p.pos.x, p.pos.y, p.glow, 1. - p.whistle if p.whistle > 0. else 0.)
	)


func _draw_reef():
	if state.has("puzzle"):
		return
	for rock: Vector3 in state.rocks:
		var at := Vector2(rock.x, rock.y)
		var shade := Color("318ca6").lerp(Color("a476a4"), .5 + .34 * cos(at.x))
		_rock(at, rock.z, shade, at.y, at.x * .015)
		for j in 6:
			var angle := at.y + j * 2.4
			var extent := rock.z * (.13 + .19 * absf(sin(angle)))
			_rock(at + Vector2.from_angle(angle) * .78 * rock.z, extent, shade, angle, angle * .01)


func _ensure_mesh(pool_arr: Array[MeshInstance3D], idx: int, shader: Shader, priority: int) -> MeshInstance3D:
	while pool_arr.size() <= idx:
		var m := MeshInstance3D.new()
		m.mesh = quad
		var mat := ShaderMaterial.new()
		mat.shader = shader
		if shader == RELIC_SHADER or shader == SLOT_SHADER or shader == PING_SHADER:
			mat.set_shader_parameter("tissue", TISSUE)
		m.material_override = mat
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(m)
		pool_arr.append(m)
	var item := pool_arr[idx]
	(item.material_override as ShaderMaterial).render_priority = priority
	return item


func _nearest_swimmer(pos: Vector2, max_dist: float = 280.0) -> Vector4:
	var near_rel := Vector4(9999.0, 9999.0, 0.0, 0.0)
	var best_d2 := max_dist * max_dist
	for pl: Dictionary in state.players.values():
		var d: Vector2 = pl.pos - pos
		var d2 := d.length_squared()
		if d2 < best_d2:
			best_d2 = d2
			near_rel = Vector4(d.x, d.y, minf(1.0, pl.vel.length() / 320.0), float(pl.glow))
	return near_rel


func _draw_puzzle(dt: float):
	if not state.has("puzzle") or state.puzzle.is_empty():
		for arr in [flora_pool, slot_pool, relic_pool, ping_pool]:
			for item in arr:
				item.visible = false
		return
	var puz: Dictionary = state.puzzle
	var half_view := span * 0.5 / zoom
	var clock: float = float(state.get("time", 0.0))
	var flora_used := 0

	# 1A. Multi-layer parallax deep background reef props (replaces baked abyss.webp).
	for prop: Dictionary in puz.get("bg_props", []):
		var par: float = float(prop.get("parallax", 0.6))
		var world_pos: Vector2 = center + (prop.pos - center) * par
		var sz := 260.0 * float(prop.get("scale", 1.5))
		if absf(world_pos.x - center.x) > half_view.x + sz or absf(world_pos.y - center.y) > half_view.y + sz:
			continue
		var kind: String = prop.get("kind", "reef_shelf")
		if not FLORA_TEX.has(kind):
			continue
		var mesh := _ensure_mesh(flora_pool, flora_used, FLORA_SHADER, -125 if par < 0.6 else -120)
		var mat: ShaderMaterial = mesh.material_override
		mesh.visible = true
		mesh.position = Vector3(world_pos.x, -world_pos.y, 0.5 + par * 1.5 + float(flora_used) * 0.004)
		mesh.rotation = Vector3(0.0, 0.0, float(prop.get("rot", 0.0)))
		mesh.scale = Vector3(sz, sz, 1.0)
		mat.set_shader_parameter("sprite_tex", FLORA_TEX[kind])
		mat.set_shader_parameter("phase", float(prop.get("phase", 0.0)))
		mat.set_shader_parameter("sway_amp", 0.012 if kind == "reef_shelf" else 0.024)
		mat.set_shader_parameter("tint_dim", float(prop.get("dim", 0.4)))
		mat.set_shader_parameter("swimmer_rel", Vector4(9999.0, 9999.0, 0.0, 0.0))
		flora_used += 1

	# 1B. Modular floating parallax plankton sprites (gently drift & react to swimmer currents!).
	var plk_idx := 0
	for prop: Dictionary in puz.get("plankton_props", []):
		var par: float = float(prop.get("parallax", 0.9))
		var drift_v: Vector2 = prop.get("drift", Vector2.ZERO)
		var base_p: Vector2 = prop.pos + drift_v * clock
		var b_min: Vector2 = puz.get("bounds_min", Vector2(-2800.0, -1800.0))
		var b_max: Vector2 = puz.get("bounds_max", Vector2(2800.0, 1800.0))
		base_p.x = wrapf(base_p.x, b_min.x, b_max.x)
		base_p.y = wrapf(base_p.y, b_min.y, b_max.y)

		var cur_ofs: Vector2 = plankton_offsets.get(plk_idx, Vector2.ZERO)
		var world_pos := center + (base_p + cur_ofs - center) * par
		# Gentle client-side displacement from nearby swimmers' wakes!
		for pl: Dictionary in state.players.values():
			var d: Vector2 = world_pos - pl.pos
			var d2 := d.length_squared()
			if d2 < 240.0 * 240.0 and d2 > 1.0:
				var dist := sqrt(d2)
				var push := (1.0 - dist / 240.0)
				cur_ofs += (d / dist * 42.0 + pl.vel * 0.35) * push * dt
		cur_ofs *= exp(-dt * 0.8)
		plankton_offsets[plk_idx] = cur_ofs
		world_pos = center + (base_p + cur_ofs - center) * par
		plk_idx += 1

		var sz := 190.0 * float(prop.get("scale", 0.6))
		if absf(world_pos.x - center.x) > half_view.x + sz or absf(world_pos.y - center.y) > half_view.y + sz:
			continue
		var mesh := _ensure_mesh(flora_pool, flora_used, FLORA_SHADER, 12 if par > 1.0 else -112)
		var mat: ShaderMaterial = mesh.material_override
		mesh.visible = true
		mesh.position = Vector3(world_pos.x, -world_pos.y, 62.0 if par > 1.0 else 3.2)
		mesh.rotation = Vector3(0.0, 0.0, float(prop.get("rot", 0.0)) + clock * float(prop.get("spin", 0.0)))
		mesh.scale = Vector3(sz, sz, 1.0)
		mat.set_shader_parameter("sprite_tex", FLORA_TEX["plankton_prop"])
		mat.set_shader_parameter("phase", float(prop.get("phase", 0.0)))
		mat.set_shader_parameter("sway_amp", 0.042)
		mat.set_shader_parameter("tint_dim", float(prop.get("dim", 0.55)))
		mat.set_shader_parameter("swimmer_rel", _nearest_swimmer(world_pos, 260.0))
		flora_used += 1

	# 1C. Wall-attached flora & hydrothermal vent chimneys.
	for prop: Dictionary in puz.get("flora", []):
		var pos: Vector2 = prop.pos
		var sz := 220.0 * float(prop.get("scale", 1.0))
		if absf(pos.x - center.x) > half_view.x + sz or absf(pos.y - center.y) > half_view.y + sz:
			continue
		var kind: String = prop.get("kind", "sea_fan")
		if not FLORA_TEX.has(kind):
			continue
		var mesh := _ensure_mesh(flora_pool, flora_used, FLORA_SHADER, -28)
		var mat: ShaderMaterial = mesh.material_override
		mesh.visible = true
		mesh.position = Vector3(pos.x, -pos.y, 28.0 + float(flora_used) * 0.005)
		mesh.rotation = Vector3(0.0, 0.0, float(prop.get("rot", 0.0)))
		mesh.scale = Vector3(sz, sz, 1.0)
		mat.set_shader_parameter("sprite_tex", FLORA_TEX[kind])
		mat.set_shader_parameter("phase", float(prop.get("phase", 0.0)))
		var sway := 0.010 if kind in ["vent", "brain_coral"] else (0.016 if kind == "tube_sponge" else (0.038 if kind in ["kelp", "feather_star"] else 0.026))
		mat.set_shader_parameter("sway_amp", sway)
		mat.set_shader_parameter("tint_dim", 0.88)
		mat.set_shader_parameter("swimmer_rel", _nearest_swimmer(pos, 280.0))
		flora_used += 1

	# 1D. Bespoke Role-Swap Polyp Shrines in the Central Sanctuary!
	for bud: Dictionary in puz.get("role_buds", []):
		var b_pos: Vector2 = bud.pos
		var tex_key := "bud_" + String(bud.role)
		if not FLORA_TEX.has(tex_key):
			continue
		var pulse := 1.0 + 0.055 * sin(clock * 2.2 + b_pos.x * 0.01)
		var sz := float(bud.radius) * 3.05 * pulse
		if absf(b_pos.x - center.x) > half_view.x + sz or absf(b_pos.y - center.y) > half_view.y + sz:
			continue
		var mesh := _ensure_mesh(flora_pool, flora_used, FLORA_SHADER, -22)
		var mat: ShaderMaterial = mesh.material_override
		mesh.visible = true
		mesh.position = Vector3(b_pos.x, -b_pos.y, 18.0)
		mesh.rotation = Vector3(0.0, 0.0, sin(clock * 0.4 + b_pos.x) * 0.08)
		mesh.scale = Vector3(sz, sz, 1.0)
		mat.set_shader_parameter("sprite_tex", FLORA_TEX[tex_key])
		mat.set_shader_parameter("phase", b_pos.x * 0.02)
		mat.set_shader_parameter("sway_amp", 0.016)
		mat.set_shader_parameter("tint_dim", 1.08)
		mat.set_shader_parameter("swimmer_rel", _nearest_swimmer(b_pos, 240.0))
		flora_used += 1

	for i in range(flora_used, flora_pool.size()):
		flora_pool[i].visible = false

	# 2. Organic, richly varied reef cavern ridges & retractable gate barriers.
	var def_wr: float = float(puz.get("wall_radius", 44.0))
	var gates: Dictionary = puz.get("gates", {})
	var wall_idx := 0
	for w in puz.walls:
		var a: Vector2
		var b: Vector2
		var wr := def_wr
		var gate_id := ""
		if w is Vector4:
			a = Vector2(w.x, w.y)
			b = Vector2(w.z, w.w)
		else:
			a = w.a
			b = w.b
			wr = float(w.get("r", def_wr))
			gate_id = w.get("gate", "")
		var open_prog := 0.0
		if not gate_id.is_empty():
			open_prog = float(gates.get(gate_id, {}).get("progress", 0.0))
			if open_prog >= 0.98:
				wall_idx += 1
				continue
		var seg := b - a
		var length := seg.length()
		var perp := Vector2(-seg.y, seg.x) / maxf(length, 1.0)
		var steps := maxi(3, ceili(length / (wr * 1.15)) + 1)
		var scale_mul := 1.0 - open_prog * 0.85
		for i in steps:
			var base_t := float(i) / float(steps - 1)
			var h := float(wall_idx * 73 + i * 37) + float(puz.get("id", 1)) * 11.7
			var t := clampf(base_t + (0.0 if (i == 0 or i == steps - 1) else sin(h * 1.91) * 0.055), 0.0, 1.0)
			var wobble := perp * (sin(h * 2.47) * wr * 0.36 + cos(h * 1.13) * wr * 0.22)
			var at := a.lerp(b, t) + wobble
			var shade: Color
			if not gate_id.is_empty():
				shade = Color("3db8b0").lerp(Color("8a5ef0"), 0.5 + 0.4 * sin(h + clock * 2.0))
			else:
				shade = Color("18536d").lerp(Color("6d477a"), 0.5 + 0.46 * sin(h * 0.71))
			# High size variation (0.72x..1.52x) so ridges feel like wild craggy reef outcrops!
			var anchor_boost := 1.25 if (i == 0 or i == steps - 1) else 1.0
			var rad := wr * anchor_boost * (0.76 + 0.58 * absf(sin(h * 1.63))) * scale_mul
			_rock(at, rad, shade, h * 0.83, h * 0.19)
			var buds := 3 + (int(absf(h * 3.0)) % 4)
			for j in buds:
				var bh := h + float(j) * 4.13
				var side_ang := bh * 2.57
				var bud_r := rad * (0.16 + 0.34 * absf(sin(bh * 1.7)))
				var bud_dist := rad * (0.58 + 0.34 * absf(cos(bh * 1.2)))
				var bud_shade := shade.lerp(Color("2f8e9e") if j % 2 == 0 else Color("8b5a94"), 0.38)
				_rock(at + Vector2.from_angle(side_ang) * bud_dist, bud_r, bud_shade, side_ang, bh * 0.09)
		wall_idx += 1

	# 3. Shape-matching carved stone sockets (slots).
	var slot_used := 0
	for slot: Dictionary in puz.get("slots", []):
		var relic := Puzzle.find_relic(puz, String(slot.relic_id))
		if relic.is_empty():
			continue
		var s_pos: Vector2 = slot.pos
		var cap_r: float = float(relic.get("radius", 30.0))
		var caps_arr := PackedVector4Array()
		var max_ext := 64.0
		for c: Vector4 in relic.capsules:
			caps_arr.append(c)
			max_ext = maxf(max_ext, Vector2(c.x, c.y).length() + cap_r)
			max_ext = maxf(max_ext, Vector2(c.z, c.w).length() + cap_r)
		var cap_count := mini(4, caps_arr.size())
		caps_arr.resize(4)
		var box_dim := (max_ext + 115.0) * 2.0
		if absf(s_pos.x - center.x) > half_view.x + box_dim * 0.6 or absf(s_pos.y - center.y) > half_view.y + box_dim * 0.6:
			continue
		var mesh := _ensure_mesh(slot_pool, slot_used, SLOT_SHADER, -35)
		var mat: ShaderMaterial = mesh.material_override
		mesh.visible = true
		mesh.position = Vector3(s_pos.x, -s_pos.y, 5.0 + float(slot_used) * 0.1)
		mesh.scale = Vector3(box_dim, box_dim, 1.0)
		mat.set_shader_parameter("capsules", caps_arr)
		mat.set_shader_parameter("capsule_count", cap_count)
		mat.set_shader_parameter("capsule_radius", cap_r)
		mat.set_shader_parameter("box_size", Vector2(box_dim, box_dim))
		mat.set_shader_parameter("angle", float(slot.angle))
		mat.set_shader_parameter("seed", float(slot_used + 1) * 2.31)
		mat.set_shader_parameter("viewport_span", span / zoom)
		mat.set_shader_parameter("hold_ratio", clampf(float(slot.get("hold", 0.0)) / Puzzle.SOLVE_HOLD, 0.0, 1.0))
		mat.set_shader_parameter("locked", 1.0 if slot.get("locked", false) else 0.0)
		mat.set_shader_parameter("is_grand", 1.0 if slot.get("is_grand", false) else 0.0)
		slot_used += 1
	for i in range(slot_used, slot_pool.size()):
		slot_pool[i].visible = false

	# 4. All sculpted optical relics (Grand T-Relic + sub-key relics).
	var relic_used := 0
	var relic_pigments := {"grand": Color("d87a3a"), "west_key": Color("3cb3a6"), "north_key": Color("c76f9e")}
	for piece: Dictionary in puz.get("relics", []):
		var p_pos: Vector2 = piece.pos
		var cap_r: float = float(piece.get("radius", 30.0))
		var caps_arr := PackedVector4Array()
		var max_extent := 64.0
		for c: Vector4 in piece.capsules:
			caps_arr.append(c)
			max_extent = maxf(max_extent, Vector2(c.x, c.y).length() + cap_r)
			max_extent = maxf(max_extent, Vector2(c.z, c.w).length() + cap_r)
		var cap_count := mini(4, caps_arr.size())
		caps_arr.resize(4)
		var box_dim := (max_extent + 76.0) * 2.0
		if absf(p_pos.x - center.x) > half_view.x + box_dim * 0.6 or absf(p_pos.y - center.y) > half_view.y + box_dim * 0.6:
			continue
		var mesh := _ensure_mesh(relic_pool, relic_used, RELIC_SHADER, -10)
		var mat: ShaderMaterial = mesh.material_override
		mesh.visible = true
		mesh.position = Vector3(p_pos.x, -p_pos.y, 48.0 + float(relic_used) * 0.2)
		mesh.scale = Vector3(box_dim, box_dim, 1.0)
		mat.set_shader_parameter("capsules", caps_arr)
		mat.set_shader_parameter("capsule_count", cap_count)
		mat.set_shader_parameter("capsule_radius", cap_r)
		mat.set_shader_parameter("box_size", Vector2(box_dim, box_dim))
		mat.set_shader_parameter("angle", float(piece.angle))
		mat.set_shader_parameter("seed", float(puz.get("id", 1)) * 1.37 + float(relic_used) * 3.1)
		mat.set_shader_parameter("pigment", relic_pigments.get(String(piece.id), Color("d87a3a")))
		mat.set_shader_parameter("radius", cap_r)
		mat.set_shader_parameter("viewport_span", span / zoom)
		mat.set_shader_parameter("defocus", minf(1.0, absf(1.0 - focus) * 0.61))
		mat.set_shader_parameter("push_local", piece.get("push_point", p_pos) - p_pos)
		mat.set_shader_parameter("push_energy", float(piece.get("push_energy", 0.0)))
		mat.set_shader_parameter("solved", 1.0 if (piece.get("locked", false) or puz.get("solved", false)) else 0.0)
		mat.set_shader_parameter("source", (lamp - p_pos) / cap_r)
		mat.set_shader_parameter("radiance", intensity)
		relic_used += 1
	for i in range(relic_used, relic_pool.size()):
		relic_pool[i].visible = false

	# 5. Organic caustic pings & soft bioluminescent clouds (zero hard geometric circles!).
	var ping_used := 0
	for ls: Dictionary in puz.get("light_sources", []):
		if ls.kind == "vent":
			var l_pos: Vector2 = ls.pos
			var l_sz: float = float(ls.radius) * 2.4
			if absf(l_pos.x - center.x) <= half_view.x + l_sz and absf(l_pos.y - center.y) <= half_view.y + l_sz:
				var m := _ensure_mesh(ping_pool, ping_used, PING_SHADER, 5)
				var mat: ShaderMaterial = m.material_override
				m.visible = true
				m.position = Vector3(l_pos.x, -l_pos.y, 12.0)
				m.scale = Vector3(l_sz, l_sz, 1.0)
				mat.set_shader_parameter("color", Color("ffae42"))
				mat.set_shader_parameter("mode", 1.0)
				mat.set_shader_parameter("intensity", 0.42 + 0.14 * sin(clock * 2.6))
				ping_used += 1

	for id in state.players:
		var pl: Dictionary = state.players[id]
		var role: String = pl.get("role", Puzzle.ROLE_SURGE)
		var col: Color = FLARE_TINT if role == Puzzle.ROLE_FLARE else (SIPHON_TINT if role == Puzzle.ROLE_SIPHON else Color("5ef2e6"))
		var g: float = float(pl.glow)
		# Soft organic ambient glow cloud around active Flares / Siphons / glowing swimmers.
		if not pl.get("dormant", false) and (role == Puzzle.ROLE_FLARE or role == Puzzle.ROLE_SIPHON or g > 0.15):
			var aura_sz := (220.0 + 130.0 * g) if role == Puzzle.ROLE_FLARE else (165.0 + 95.0 * g)
			var m := _ensure_mesh(ping_pool, ping_used, PING_SHADER, 4)
			var mat: ShaderMaterial = m.material_override
			m.visible = true
			m.position = Vector3(pl.pos.x, -pl.pos.y, 52.0)
			m.scale = Vector3(aura_sz, aura_sz, 1.0)
			mat.set_shader_parameter("color", col)
			mat.set_shader_parameter("mode", 1.0)
			mat.set_shader_parameter("intensity", (0.28 + 0.42 * g) if role == Puzzle.ROLE_FLARE else (0.18 + 0.35 * g))
			ping_used += 1
		# Spawn a new independent ping wave whenever ping_age resets, letting prior rings finish!
		var age: float = float(pl.get("ping_age", 2.4))
		var prev_age: float = float(_prev_ping_age.get(id, 2.4))
		if age < 0.25 and (prev_age > age + 0.05 or prev_age >= 2.39):
			active_pings.append({
				"pos": pl.get("ping_pos", pl.pos),
				"color": col,
				"age": age,
				"max_age": 2.4,
				"size": 1250.0 if role == Puzzle.ROLE_FLARE else (680.0 if role == Puzzle.ROLE_SIPHON else 520.0),
				"intensity": 1.05 if role == Puzzle.ROLE_FLARE else 0.72,
			})
		_prev_ping_age[id] = age

	for i in range(active_pings.size() - 1, -1, -1):
		var pw: Dictionary = active_pings[i]
		pw.age = float(pw.age) + dt
		if float(pw.age) >= float(pw.max_age):
			active_pings.remove_at(i)
			continue
		var frac := clampf(float(pw.age) / float(pw.max_age), 0.0, 1.0)
		var ppos: Vector2 = pw.pos
		var m := _ensure_mesh(ping_pool, ping_used, PING_SHADER, 6)
		var mat: ShaderMaterial = m.material_override
		m.visible = true
		m.position = Vector3(ppos.x, -ppos.y, 55.0 + float(ping_used) * 0.05)
		m.scale = Vector3(float(pw.size), float(pw.size), 1.0)
		mat.set_shader_parameter("color", pw.color)
		mat.set_shader_parameter("mode", 0.0)
		mat.set_shader_parameter("progress", frac)
		mat.set_shader_parameter("intensity", float(pw.intensity))
		ping_used += 1

	for i in range(ping_used, ping_pool.size()):
		ping_pool[i].visible = false


func _focus_lens(me: Dictionary):
	lens.size = span
	optics.set_shader_parameter("span", span)
	optics.set_shader_parameter("zoom", zoom)
	optics.set_shader_parameter("eye", screen(me.pos))
	optics.set_shader_parameter("depth", focus)
	optics.set_shader_parameter("focus_kick", minf(absf(focus - me.z), 1.))
	var v_rad := 0.0
	if state.has("puzzle"):
		var r: String = me.get("role", Puzzle.ROLE_SURGE)
		var l_frac := clampf(float(me.get("light", 100.0)) / maxf(1.0, float(me.get("max_light", 100.0))), 0.0, 1.0)
		var in_sanctuary := Puzzle.in_hub(state.puzzle, me.pos)
		if me.get("dormant", false):
			v_rad = 175.0
		elif r == Puzzle.ROLE_SURGE:
			var base_v := lerpf(190.0, 360.0, sqrt(l_frac))
			v_rad = (base_v + (140.0 if in_sanctuary else 0.0)) + 90.0 * float(me.get("glow", 0.0))
		elif r == Puzzle.ROLE_SIPHON:
			v_rad = lerpf(240.0, 560.0, sqrt(l_frac)) + 100.0 * float(me.get("glow", 0.0))
		elif l_frac < 0.25:
			v_rad = lerpf(320.0, 1100.0, l_frac / 0.25)
	optics.set_shader_parameter("vision_radius", v_rad)
	var subjects := PackedVector4Array()
	for b in state.players.values() + state.segments.values():
		var pt := screen(b.pos)
		subjects.append(Vector4(pt.x, pt.y, 60. * zoom, b.z))
	optics.set_shader_parameter("count", mini(10, subjects.size()))
	subjects.resize(10)
	optics.set_shader_parameter("subjects", subjects)


func present(snapshot: Dictionary, player: int, dt: float):
	if not snapshot.players.has(player):
		return
	state = snapshot
	who = player
	var me: Dictionary = state.players[who]
	current.step(state, dt)
	_prepare(state, me, dt)
	used = 0
	_draw_reef()
	_draw_puzzle(dt)
	puzzle_view.present(self, dt)
	cells.present(self, dt)
	for n in range(used, pool.size()):
		pool[n].visible = false
	drift.update_flow(self, dt)
	_focus_lens(me)
