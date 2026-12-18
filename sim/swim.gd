extends RefCounted
## Damped XPBD swimmer. Two 120 Hz microsteps per 60 Hz host tick.
## Every link exchanges momentum with its neighbours. The head has enough
## effective mass to tow a long tail without surrendering steering to it.
const Habitat = preload("habitat.gd")
const PITCH := 71.0
const PASSES := 4
const HEAD_WEIGHT := 0.030
# Acceleration is in world units per second squared. 324 is the single
# cell's terminal speed where propulsion and viscous + form drag balance.
const MAX_SPEED := 324.0
const VISCOSITY := 2.30
const FORM_DRAG := 0.00765
const PROPULSION := MAX_SPEED * (VISCOSITY + MAX_SPEED * FORM_DRAG)


# Solver data lives for a tick. Only the physical and animation state on the
# dictionaries travels over the wire. References run strictly from tip to head.
class Body:
	var data: Dictionary
	var parent: Body
	var swimmer: Dictionary
	var hand: Dictionary
	var point: Vector2
	var start: Vector2
	var weight: float
	var radius: float
	var head: bool
	var depth: int
	var link: int
	var rest: float
	var bend: float
	var tension: float
	var torque: float
	var approach: bool
	var compression := Vector2.ZERO
	var rocks: Array[Vector3] = []

	func _init(source: Dictionary, lead: Dictionary, index: int, prev: Body = null):
		data = source
		swimmer = lead
		link = index
		parent = prev
		head = index == 0
		depth = source.z
		radius = 35.0 if head else 30.0
		weight = HEAD_WEIGHT if head else 1.0
		point = source.pos


var bodies: Array[Body] = []
var _bounds_min := Vector2(-1050.0, -720.0)
var _bounds_max := Vector2(3300.0, 720.0)
var _use_rocks := true


func _build(world: Dictionary, hands: Dictionary) -> void:
	bodies.clear()
	if world.has("puzzle") and not world.puzzle.is_empty():
		_bounds_min = world.puzzle.get("bounds_min", Vector2(-2800.0, -1800.0))
		_bounds_max = world.puzzle.get("bounds_max", Vector2(2800.0, 1800.0))
		_use_rocks = false
	else:
		_bounds_min = Vector2(-1050.0, -720.0)
		_bounds_max = Vector2(3300.0, 720.0)
		_use_rocks = true
	for p: Dictionary in world.players.values():
		var anchor := Body.new(p, p, 0)
		bodies.append(anchor)
		var n := 1
		for id in p.tail:
			anchor = Body.new(world.segments[id], p, n, anchor)
			bodies.append(anchor)
			n += 1
	for b: Dictionary in world.segments.values():
		if not b.owner:
			bodies.append(Body.new(b, {}, -1))
	for body in bodies:
		if not body.head:
			body.hand = hands.get(body.data.id, {})
		# Broad-phase margin covers a frame of dragging plus an obstacle contact.
		if _use_rocks:
			for rock: Vector3 in world.rocks:
				var margin := rock.z + body.radius + 100.0
				if body.point.distance_squared_to(Vector2(rock.x, rock.y)) < margin * margin:
					body.rocks.append(rock)


func _thrust(part: Body, h: float) -> void:
	var p := part.data
	var drive: Vector2 = p.drive
	var force := drive.length()
	p.effort = lerpf(p.effort, force, 1.0 - exp(-h * (10.0 if force > p.effort else 4.8)))
	p.phase += TAU * h * (0.36 + 0.70 * p.effort)
	# Each key pushes water in the opposing direction. Keeping existing
	# velocity through turns makes a new perpendicular input carve an arc.
	var velocity: Vector2 = p.vel
	var speed := velocity.length()
	# Low-speed damping absorbs the last tug of a long chain at rest.
	# It fades continuously, so a light tap can still produce a tiny drift.
	var settling := 2.2 * (1.0 - smoothstep(6.0, 30.0, speed))
	var drag := (VISCOSITY + FORM_DRAG * speed + settling) * velocity
	var counterstroke := clampf(-drive.dot(velocity) / 200.0, 0.0, 1.0)
	var assist := 1.0 + HEAD_WEIGHT * 0.44 * minf(p.tail.size(), 8)
	var thrust := PROPULSION * assist * (1.0 + 0.23 * counterstroke) * drive
	velocity += (thrust - drag) * h
	part.point += velocity * h

	# Tilt follows the path rather than the key press. A speed dead band
	# keeps compression and idle motion from swivelling the whole colony.
	# Any lingering spin during the glide dissipates. The head must not
	# continually steer itself into reactions from a trailing heavy chain.
	var tracking := smoothstep(15.0, 66.0, speed) * maxf(force, p.effort)
	var angle: float = p.dir.angle_to(velocity) * tracking
	if absf(angle) > PI - 0.02:
		angle = PI * (-1.0 if p.turn < 0.0 else 1.0)
	var turn_goal := clampf(angle * 1.45, -1.0, 1.0)
	p.turn = lerpf(p.turn, turn_goal, 1.0 - exp(-h * 29.0))
	p.dir = p.dir.rotated(p.turn * 10.0 * h).normalized()


func _catch(part: Body, target: Vector2, h: float) -> void:
	# Exact critically damped point spring with a travel limit. Mouse samples
	# can arrive a screen apart. A released drag still lands on its last point.
	var displacement := part.point - target
	var frequency := 103.0
	var tangent: Vector2 = part.data.vel + frequency * displacement
	var next := target + (displacement + tangent * h) * exp(-frequency * h)
	part.point = part.point.move_toward(next, 2620.0 * h)


func _predict(part: Body, h: float) -> void:
	part.start = part.point
	part.compression = Vector2.ZERO
	if part.head:
		_thrust(part, h)
		return
	var b := part.data
	if not part.parent:
		b.effort = lerpf(b.effort, 0.0, 1.0 - exp(-h * 6.0))
		b.phase += TAU * h * (0.38 + 0.055 * sin(b.id) + 0.70 * b.effort)
		if not part.hand.is_empty() and not part.hand.pulling:
			_catch(part, part.hand.dest, h)
		else:
			b.vel *= exp(-5.5 * h)
			part.point += b.vel * h
		return

	var p := part.swimmer
	part.tension = 0.0
	part.torque = 0.0
	var n := part.link - 1
	# The cells pulse slightly out of phase. Most bending comes from
	# inertia and contact, with just a small offset for the living joints.
	var phase: float = p.phase - 1.04 * n - (0.96 if n > 0 else 0.0)
	b.effort = lerpf(b.effort, p.effort, 1.0 - exp(-h * 12.0))
	b.phase += TAU * h * (0.36 + 0.70 * p.effort)
	# Ease back into step after a handoff without resetting the pulse.
	b.phase += wrapf(phase - 0.78 - b.phase, -PI, PI) * (1.0 - exp(-h * 4.0))
	var strength: float = p.effort
	var amplitude := 0.044 + 0.054 * strength + 0.004 * minf(n, 5)
	part.bend = amplitude * sin(phase - 0.9) + 0.015 * sin(phase * 2.0 + 0.7)
	part.rest = PITCH - (0.75 + strength * 0.9) * sin(phase)
	var axis := part.parent.point.direction_to(part.point)
	var axial: Vector2 = axis * b.vel.dot(axis)
	var side: Vector2 = b.vel - axial
	# Partial shelter in the wake, slightly higher drag across the link.
	var velocity := axial * exp(-2.8 * h) + side * exp(-3.95 * h)
	part.point += velocity * h
	if not part.hand.is_empty():
		part.point = part.point.lerp(part.hand.dest, 1.0 - exp(-54.0 * h))
	part.approach = b.reeling and part.point.distance_squared_to(part.parent.point) > 96.0 * 96.0
	if part.approach:
		var target := part.parent.point + axis * PITCH
		part.point = part.point.move_toward(target, 720.0 * h)
	else:
		b.reeling = false


func _joint(b: Body, h: float) -> void:
	var a := b.parent
	if b.approach:
		return
	var gap := b.point - a.point
	var distance := gap.length()
	if distance < 0.01:
		return
	var axis := gap / distance
	var inverse_mass := a.weight + b.weight
	# Damped extended position-based dynamics. The accumulated multiplier
	# makes compliance independent of the number of solver sweeps.
	var alpha := 1.0 / (2250.0 * h * h)
	var gamma := 48.0 / (2250.0 * h)
	var strain_rate := axis.dot((b.point - b.start) - (a.point - a.start))
	var impulse := b.rest - distance - alpha * b.tension - gamma * strain_rate
	impulse /= inverse_mass * (1.0 + gamma) + alpha
	b.tension += impulse
	var predicted := distance + inverse_mass * impulse
	# Limit extension when wedged. Normal swimming stays in the soft range.
	impulse += (clampf(predicted, 60.0, 89.0) - predicted) / inverse_mass
	var correction := axis * impulse
	a.point -= correction * a.weight
	b.point += correction * b.weight


func _muscle(b: Body, h: float) -> void:
	var a := b.parent
	if b.approach or a.approach:
		return
	var base := a.parent
	var u: Vector2 = a.point - base.point if base else -a.data.dir * PITCH
	var v := b.point - a.point
	# Gradient of the signed angle from u to v. The two free ends exert
	# equal and opposite torques on the centre. Scale radians into pixels.
	var gv := Vector2(-v.y, v.x) * (PITCH / maxf(v.length_squared(), 1600.0))
	var gu := Vector2(-u.y, u.x) * (PITCH / maxf(u.length_squared(), 1600.0)) if base else Vector2.ZERO
	var centre := -gv - gu
	var effective := a.weight * centre.length_squared() + b.weight * gv.length_squared()
	var rate := centre.dot(a.point - a.start) + gv.dot(b.point - b.start)
	if base:
		effective += base.weight * gu.length_squared()
		rate += gu.dot(base.point - base.start)
	var error := clampf(wrapf(u.angle_to(v) - b.bend, -PI, PI), -1.48, 1.48)
	var stiffness := 157.0 if base else (305.0 if b.swimmer.tail.size() > 1 else 208.0)
	var alpha := 1.0 / (stiffness * h * h)
	var gamma := (9.5 if base else 17.0) / (stiffness * h)
	var delta := -(PITCH * error + alpha * b.torque + gamma * rate)
	delta /= effective * (1.0 + gamma) + alpha
	b.torque += delta
	b.point += gv * (delta * b.weight)
	a.point += centre * (delta * a.weight)
	if base:
		base.point += gu * (delta * base.weight)


func _contacts() -> void:
	for i in bodies.size():
		var a := bodies[i]
		for j in range(i):
			var b := bodies[j]
			if a.depth != b.depth:
				continue
			var distance := a.radius + b.radius - 3.0
			var gap := a.point - b.point
			if gap.length_squared() >= distance * distance:
				continue
			# A dragged body can pass over the head to latch onto it. An
			# attached segment resumes sharing load on the very next tick.
			if (a.hand and not a.parent) or (b.hand and not b.parent):
				continue
			var normal := gap.normalized() if not gap.is_zero_approx() else Vector2.DOWN
			var correction := normal * ((distance - gap.length()) / (a.weight + b.weight))
			a.point += correction * a.weight
			b.point -= correction * b.weight
			a.compression -= correction * a.weight
			b.compression += correction * b.weight
	for a in bodies:
		var start := a.point
		if _use_rocks:
			a.point = Habitat.terrain(a.rocks, a.point, a.radius)
		else:
			a.point = a.point.clamp(_bounds_min + Vector2(a.radius, a.radius), _bounds_max - Vector2(a.radius, a.radius))
		a.compression += start - a.point


func _commit(part: Body, h: float) -> void:
	var b := part.data
	var velocity := (part.point - part.start) / h
	b.pos = part.point
	# The membrane stores contact pressure separately from center-of-mass
	# velocity. Mainly deform the side facing the obstacle. A short impulse
	# at impact rings down even after the swimmer glides clear of the rock.
	var squeeze: Vector2 = b.squeeze
	var rate: Vector2 = b.squeeze_rate
	var pressure := part.compression / h
	var target := (pressure / 95.).limit_length(1.)
	rate += ((target - squeeze) * 925. - rate * 39.) * h
	if pressure.length() > 97.:
		rate += pressure.limit_length(480.) * .054
	b.squeeze = (squeeze + rate * h).limit_length(1.)
	b.squeeze_rate = rate.limit_length(34.)
	if part.head:
		b.vel = velocity.limit_length(455.0)
		return
	var max_speed := 2620.0 if part.hand else (1110.0 if part.approach else 810.0)
	b.vel = velocity.limit_length(max_speed)
	# Quantized position differences can sustain tiny velocities indefinitely
	# far from the origin. Let a loose, nearly stationary cell settle in place.
	if not part.parent and not part.hand and b.vel.length_squared() < 0.25:
		b.vel = Vector2.ZERO
	b.pop = maxf(0.0, b.pop - h * 3.6)
	var facing: Vector2 = b.dir
	var strain := 0.0
	if part.parent:
		facing = part.point.direction_to(part.parent.point)
		strain = clampf(part.point.distance_to(part.parent.point) / PITCH - 1.0, -0.22, 0.38)
	elif velocity.length_squared() > 300:
		facing = velocity.normalized()
	if not facing.is_zero_approx():
		b.dir = b.dir.rotated(b.dir.angle_to(facing) * (1.0 - exp(-h * 21.0))).normalized()
	b.stretch = lerpf(b.stretch, strain, 1.0 - exp(-21 * h))


func advance(world: Dictionary, hands: Dictionary, dt: float) -> void:
	_build(world, hands)
	var count := clampi(roundi(dt * 120), 1, 8)
	var h := dt / count
	# Resolve spawn, depth-change and reattachment overlaps before measuring
	# velocity, to avoid injecting the separation impulse into the next step.
	_contacts()
	for _step in count:
		for part in bodies:
			_predict(part, h)
		for sweep in PASSES:
			for i in bodies.size():
				var part := bodies[i if sweep % 2 == 0 else bodies.size() - 1 - i]
				if part.parent:
					_muscle(part, h)
					_joint(part, h)
			_contacts()
		for part in bodies:
			_commit(part, h)
	for id in hands.keys():
		var hand: Dictionary = hands[id]
		if hand.released:
			var b: Dictionary = world.segments[id]
			hand.lifetime -= dt
			if hand.lifetime <= 0 or (b.pos.distance_to(hand.dest) < 0.6 and b.vel.length() < 30):
				hands.erase(id)
				b.vel = Vector2.ZERO
