extends RefCounted
## Lightweight client-side 2D Boids simulation for Midwater Ostracod Blooms.
## Produces natural schooling/swirling bioluminescent swarms that scatter and eddy
## organically whenever a swimmer glides through them.

class Boid:
	var pos: Vector2
	var vel: Vector2
	var phase: float
	var size: float
	var golden: bool

	func _init(p: Vector2, v: Vector2, ph: float, sz: float, g: bool):
		pos = p
		vel = v
		phase = ph
		size = sz
		golden = g


var flocks := {}  # bloom_id -> Array[Boid]


func step_and_get(blooms: Array, players: Dictionary, dt: float) -> Dictionary:
	var h := clampf(dt, 0.001, 0.05)
	var active_ids := {}

	for bloom: Dictionary in blooms:
		var bid := int(bloom.id)
		active_ids[bid] = true
		var anchor: Vector2 = bloom.pos
		var rad: float = float(bloom.get("radius", 115.0))
		var charge: float = float(bloom.get("charge", 1.0))

		if not flocks.has(bid):
			var arr: Array[Boid] = []
			for i in 18:
				var ang := float(i) * 2.399 + float(bid) * 1.7
				var r := (0.2 + 0.75 * fposmod(float(i) * 0.37, 1.0)) * rad
				var p := anchor + Vector2.from_angle(ang) * r
				var v := Vector2.from_angle(ang + PI * 0.5) * (42.0 + float(i % 4) * 12.0)
				arr.append(Boid.new(p, v, float(i) * 1.13 + float(bid), 2.4 + float(i % 3) * 0.9, i % 3 == 0))
			flocks[bid] = arr

		var flock: Array = flocks[bid]
		var visible_count := maxi(3, int(round(float(flock.size()) * clampf(charge, 0.15, 1.0))))

		for i in visible_count:
			var b: Boid = flock[i]
			var sep := Vector2.ZERO
			var ali := Vector2.ZERO
			var coh := Vector2.ZERO
			var neighbors := 0

			for j in visible_count:
				if i == j:
					continue
				var o: Boid = flock[j]
				var d := b.pos - o.pos
				var d2 := d.length_squared()
				if d2 < 78.0 * 78.0 and d2 > 0.01:
					var dist := sqrt(d2)
					if dist < 34.0:
						sep += d / (dist * dist) * 480.0
					ali += o.vel
					coh += o.pos
					neighbors += 1

			var accel := Vector2.ZERO
			if neighbors > 0:
				ali = (ali / float(neighbors) - b.vel) * 1.6
				coh = (coh / float(neighbors) - b.pos) * 0.9
				accel += sep + ali + coh

			# Soft tether + gentle orbital swirl around the drifting bloom anchor.
			var to_home := anchor - b.pos
			var home_d := to_home.length()
			if home_d > rad * 0.65:
				accel += to_home * 1.9
			else:
				accel += to_home * 0.35
			if home_d > 1.0:
				var tangent := Vector2(-to_home.y, to_home.x) / home_d
				accel += tangent * 36.0

			# Swimmer wake scatter & vortex eddy!
			for pl: Dictionary in players.values():
				var away: Vector2 = b.pos - pl.pos
				var d2 := away.length_squared()
				if d2 < 185.0 * 185.0 and d2 > 1.0:
					var dist := sqrt(d2)
					var push := (1.0 - dist / 185.0)
					accel += (away / dist) * (240.0 * push) + pl.vel * (0.65 * push)

			b.vel += accel * h
			var spd := b.vel.length()
			if spd > 135.0:
				b.vel = b.vel / spd * 135.0
			elif spd < 28.0:
				b.vel = (b.vel.normalized() if spd > 0.1 else Vector2.RIGHT) * 28.0
			b.pos += b.vel * h

	for bid in flocks.keys():
		if not active_ids.has(bid):
			flocks.erase(bid)

	return flocks
