extends Node2D
## One implicit liquid surface per connected colony. Simulation positions stay
## exact. Inertia of the contents and membrane is local to each observer.
const Cytosol = preload("cytosol.gd")
const CAPACITY := 10
const LIGHTS := 8
const MARGIN := 98.
const MAX_OFFSET := 146.
const SKIN = preload("life.gdshader")
const TISSUE = preload("tissue.png")
const HEAD_RADIUS := 41.
const BODY_RADIUS := 34.


class Cell:
	var cytosol := Cytosol.new()
	var pos: Vector2
	var previous: Vector2
	var fluid: Vector2
	var fluid_speed: Vector2
	var distortion: Vector2
	var shape_speed: Vector2
	var pull: Vector2
	var contact: Vector2
	var kind: int
	var radius: float
	var tint: Color
	var focus_plane: float
	var light: float
	var over: float
	var phase: float
	var spin: float
	var last_pop: float
	var id: int
	var link: int
	var releasing := false
	var bond := 1.

	# A unit vector at twice the axis angle encodes a traceless 2x2 strain.
	# This also makes opposing velocities generate the same stretch axis.
	func axis(v: Vector2) -> Vector2:
		var unit := v.normalized()
		return Vector2(unit.x * unit.x - unit.y * unit.y, 2. * unit.x * unit.y)

	func step(source: Dictionary, dt: float):
		var vel: Vector2 = source.get("vel", Vector2.ZERO)
		var pop: float = source.get("pop", 0.)
		var delta := (vel - previous).limit_length(500.)
		previous = vel
		contact = source.get("squeeze", Vector2.ZERO)
		phase = source.get("phase", 0.)
		# Carry the nucleus through a change of course. Springs are integrated in
		# small steps so the response survives slow browser frames and rapid drags.
		fluid_speed -= delta * .0105
		if pop > last_pop + .12:
			shape_speed += axis(source.get("dir", Vector2.RIGHT)) * 3.5
		last_pop = pop
		var speed := minf(1.5, vel.length() / 335.)
		var flow_axis := axis(vel)
		var target := flow_axis * (.068 * speed * speed)
		# A quick stop flattens the front, then the membrane relaxes while
		# the still-moving nucleus is displaced towards the contact point.
		var braking := maxf(0., -delta.dot(vel.normalized()))
		shape_speed -= flow_axis * minf(1.55, braking * .011)
		target += pull
		pull *= exp(-dt * 17.)
		target += axis(source.get("dir", Vector2.RIGHT)) * source.get("stretch", 0.) * .28
		target += Vector2.from_angle(phase * .55 + id) * .019
		var steps := maxi(1, ceili(dt * 120.))
		var h := dt / steps
		for i in steps:
			fluid_speed += (-fluid * 98. - fluid_speed * 8.7) * h
			fluid = (fluid + fluid_speed * h).limit_length(.235)
			shape_speed += ((target - distortion) * 258. - shape_speed * 12.2) * h
			distortion = (distortion + shape_speed * h).limit_length(.16)
		cytosol.step(vel, contact, distortion, pop, dt, id)
		spin += dt * (.22 + .23 * speed + clampf(vel.cross(fluid) * .009, -1., 1.))


# Copy the complete, already-lit scene before the first cell. Later
# layers only need a fresh screen read if a preceding colony can be seen
# through the region sampled by the current refracted rays.
class Pass:
	var copy := BackBufferCopy.new()
	var glass := ColorRect.new()
	var shader := ShaderMaterial.new()

	func install(root: Node2D):
		copy.copy_mode = BackBufferCopy.COPY_MODE_DISABLED
		shader.shader = SKIN
		shader.set_shader_parameter("tissue", TISSUE)
		glass.material = shader
		glass.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.add_child(copy)
		root.add_child(glass)

	func hide():
		copy.hide()
		glass.hide()


var pool: Array[Pass] = []
var dirty: Array[Rect2] = []
var used := 0
var cache := {}
var active := {}
var view
var dt := 0.
var last_clock := -1.


func _cell(id: int, source: Dictionary, kind: int, c: Color, parent: int = 0) -> Cell:
	var cell: Cell = cache.get(id)
	if cell == null:
		cell = Cell.new()
		cache[id] = cell
		cell.previous = source.get("vel", Vector2.ZERO)
		cell.id = id
		cell.link = parent
		cell.spin = fposmod(id * 1.67, TAU)
	active[id] = true
	cell.pos = source.pos
	cell.focus_plane = source.z
	cell.kind = kind
	cell.tint = c
	cell.light = source.glow
	cell.radius = (HEAD_RADIUS if kind == 0 else BODY_RADIUS) * (1. + .027 * (source.z - view.focus))
	cell.over = 1. if id < 0 and (view.hover == -id or source.get("holder", 0)) else 0.
	# A former neighbour remains optically connected for a fraction of a
	# second while the membrane pinches off. Only the solver owns gameplay.
	if parent == 0 and cell.link != 0:
		cell.releasing = true
		cell.bond = maxf(0., cell.bond - dt * 4.6)
		if cell.bond <= 0.:
			cell.link = 0
			cell.releasing = false
	else:
		if cell.link != parent or cell.releasing:
			cell.link = parent
			cell.bond = 0.
		cell.releasing = false
		cell.bond = minf(1., cell.bond + dt * 6.8)
	cell.step(source, dt)
	return cell


func _segment(id: int, parent := 0) -> Cell:
	var b: Dictionary = view.state.segments[id]
	if b.kind == "lantern":
		return _cell(-id, b, 1, view.LANTERN, parent)
	return _cell(-id, b, 2, view.ECHO, parent)


# Keep light positions relative to the colony. Bright neighbours travel
# through the field as reflections, even when the light leaves the screen.
func _lights(mat: ShaderMaterial, center: Vector2, plane: float):
	var lights := PackedVector4Array()
	var tints := PackedVector3Array()
	var state: Dictionary = view.state
	for id in state.players:
		var p: Dictionary = state.players[id]
		if p.glow <= .005 or lights.size() >= LIGHTS:
			continue
		var pos: Vector2 = p.pos - center
		var color: Color = view.PALETTE[(id - 1) % 6]
		lights.append(Vector4(pos.x, pos.y, (p.z - plane) * 72., p.glow))
		tints.append(Vector3(color.r, color.g, color.b))
	for id in state.segments:
		var b: Dictionary = state.segments[id]
		if b.glow <= .005 or lights.size() >= LIGHTS:
			continue
		var pos: Vector2 = b.pos - center
		var color: Color = view.LANTERN if b.kind == "lantern" else view.ECHO
		lights.append(Vector4(pos.x, pos.y, (b.z - plane) * 72., b.glow))
		tints.append(Vector3(color.r, color.g, color.b))
	mat.set_shader_parameter("light_count", lights.size())
	if not lights.is_empty():
		lights.resize(LIGHTS)
		tints.resize(LIGHTS)
		mat.set_shader_parameter("sources", lights)
		mat.set_shader_parameter("emissions", tints)


func _submit(chain: Array[Cell]):
	if chain.is_empty():
		return
	var bounds := Rect2(chain[0].pos, Vector2.ZERO)
	for cell in chain:
		bounds = bounds.expand(cell.pos)
	bounds = bounds.grow(MARGIN)
	var visible_size: Vector2 = view.span / view.zoom
	if not bounds.intersects(Rect2(view.center - visible_size * .5, visible_size)):
		return
	if used == pool.size():
		var layer := Pass.new()
		layer.install(self)
		pool.append(layer)
	var positions := PackedVector4Array()
	var colors := PackedVector4Array()
	var motion := PackedVector4Array()
	var forces := PackedVector4Array()
	var internal := PackedVector4Array()
	var slosh := PackedVector4Array()
	var beads := PackedVector4Array()
	var center := bounds.get_center()
	var last: Cell
	for b in chain:
		var p := b.pos - center
		var fusion := 0.
		if last:
			# Smooth maximum of squared surface heights. The liquid waist gets
			# thinner under tension and breaks cleanly during a long recall.
			var d := last.pos.distance_to(b.pos)
			var gap := d - last.radius - b.radius
			fusion = (
				(1120. + 71. * maxf(0., gap))
				* smoothstep(0., 1., b.bond)
				* (1. - smoothstep(14., 30., gap))
			)
			if b.releasing:
				var direction := b.pos - last.pos
				var tension := b.axis(direction) * sin(b.bond * PI) * .11
				b.pull = tension
				last.pull = tension * .63
				fusion += 110. * maxf(gap, 0.) * b.bond * (1. - smoothstep(17., 32., gap))
		positions.append(Vector4(p.x, p.y, b.radius, b.kind))
		colors.append(Vector4(b.tint.r, b.tint.g, b.tint.b, b.light))
		motion.append(Vector4(b.distortion.x, b.distortion.y, b.fluid.x, b.fluid.y))
		forces.append(Vector4(b.contact.x, b.contact.y, fusion, b.phase))
		internal.append(Vector4(b.spin, b.over, fposmod(b.id * .781, 17.), b.last_pop))
		slosh.append(b.cytosol.wobble)
		beads.append_array(b.cytosol.beads)
		last = b
	var item := pool[used]
	var mat := item.shader
	var visible_bounds := Rect2(view.screen(bounds.position), bounds.size * view.zoom)
	item.glass.position = visible_bounds.position
	item.glass.size = visible_bounds.size
	item.glass.visible = true

	var capture := item.copy
	capture.visible = true
	if used == 0:
		capture.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	else:
		var required := visible_bounds.grow(MAX_OFFSET * view.zoom)
		var patch := Rect2()
		for prev in dirty:
			if prev.intersects(required):
				var region := prev.intersection(required)
				patch = patch.merge(region) if patch.has_area() else region
		if patch.has_area():
			capture.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
		else:
			capture.copy_mode = BackBufferCopy.COPY_MODE_DISABLED
	dirty.append(visible_bounds)
	used += 1
	mat.set_shader_parameter("count", chain.size())
	mat.set_shader_parameter("box_size", bounds.size)
	_lights(mat, center, chain[0].focus_plane)
	mat.set_shader_parameter("viewport_span", visible_size)
	mat.set_shader_parameter("defocus", minf(1., absf(chain[0].focus_plane - view.focus) * .61))
	for data in [positions, colors, motion, forces, internal, slosh]:
		data.resize(CAPACITY)
	beads.resize(CAPACITY * Cytosol.COUNT)
	mat.set_shader_parameter("inclusions", beads)
	mat.set_shader_parameter("slosh", slosh)
	mat.set_shader_parameter("layer_depth", chain[0].focus_plane)
	mat.set_shader_parameter("cells", positions)
	mat.set_shader_parameter("dyes", colors)
	mat.set_shader_parameter("motion", motion)
	mat.set_shader_parameter("forces", forces)
	mat.set_shader_parameter("internal", internal)


func _plane(plane: int):
	var s: Dictionary = view.state
	var loose_cells := {}
	var joins := {}
	for id in s.segments:
		var b: Dictionary = s.segments[id]
		if b.z == plane and not b.owner:
			var floating := _segment(id)
			loose_cells[floating.id] = floating
			if floating.releasing:
				joins[floating.link] = floating
	var swimmers: Array = s.players.keys()
	swimmers.erase(view.who)
	swimmers.append(view.who)
	for id in swimmers:
		var p: Dictionary = s.players[id]
		if p.z != plane:
			continue
		var role: String = p.get("role", "surge")
		var tint: Color = view.PALETTE[(id - 1) % 6]
		if s.has("puzzle"):
			if role == "flare":
				tint = view.FLARE_TINT
			elif role == "siphon":
				tint = view.SIPHON_TINT
			if p.get("dormant", false):
				tint = tint.darkened(0.65)
		var last := _cell(id, p, 0, tint)
		var group: Array[Cell] = [last]
		for i in p.tail:
			var part := _segment(i, last.id)
			if group.size() == CAPACITY or part.pos.distance_to(last.pos) > 113.:
				_submit(group)
				group = []
			group.append(part)
			last = part
		# A middle pull may release several neighbours at once. Finish
		# drawing the short-lived bridges in the order of the former tail.
		while joins.has(last.id) and group.size() < CAPACITY:
			var loose: Cell = joins[last.id]
			if loose.pos.distance_to(last.pos) > 110.:
				loose.link = 0
				break
			loose_cells.erase(loose.id)
			group.append(loose)
			last = loose
		_submit(group)
	for cell: Cell in loose_cells.values():
		_submit([cell])


func present(stage, delta: float):
	view = stage
	if view.state.time < last_clock:
		cache.clear()
	last_clock = view.state.time
	dt = clampf(delta, .0001, .055)
	active.clear()
	dirty.clear()
	used = 0
	var plane: int = view.state.players[view.who].z
	for other in 3:
		if other != plane:
			_plane(other)
	_plane(plane)
	for n in range(used, pool.size()):
		pool[n].hide()
	for id in cache.keys():
		if not active.has(id):
			cache.erase(id)
