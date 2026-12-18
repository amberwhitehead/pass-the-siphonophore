extends SceneTree
## Run with godot --headless --script res://sim/test_puzzle.gd
const Pond = preload("pond.gd")
const Puzzle = preload("puzzle.gd")
const Habitat = preload("habitat.gd")

var errors := 0


func _initialize() -> void:
	_test_scaling_and_map()
	_test_roles_and_hub_switching()
	_test_light_ecology_and_siphon()
	_test_push_asymmetry_and_torque()
	_test_universal_linking_rope_and_cable()
	_test_slots_angle_and_gate_unlock()
	print("Puzzle checks complete, %d failures" % errors)
	quit(1 if errors else 0)


func _check(ok: bool, msg: String) -> void:
	if not ok:
		errors += 1
		push_error(msg)


func _test_scaling_and_map() -> void:
	var small := Puzzle.generate(1, 2, 42)
	var target := Puzzle.generate(2, 6, 42)
	var medium := Puzzle.generate(3, 18, 42)
	var large := Puzzle.generate(4, 80, 42)

	_check(small.piece.mass < target.piece.mass, "Target (6) mass should exceed small (2)")
	_check(target.piece.mass < medium.piece.mass, "Medium (18) mass should exceed target (6)")
	_check(medium.piece.mass < large.piece.mass, "Large (80) mass should exceed medium (18)")
	_check(target.relics.size() == 3, "Expected 3 relics (grand + 2 sub-keys)")
	_check(target.slots.size() == 3, "Expected 3 carved stone slots")
	_check(target.gates.size() == 2, "Expected 2 retractable reef gates")
	_check(target.flora.size() > 20, "Expected modular flora props across the map")


func _test_roles_and_hub_switching() -> void:
	var sim := Pond.new()
	sim.start_puzzle(1, 6, 101)
	_check(sim.state.segments.is_empty(), "Puzzle mode should clear stray sandbox starter cells")
	for i in range(1, 8):
		sim.add_player(i)
	var counts := {"surge": 0, "flare": 0, "siphon": 0}
	for id in sim.state.players:
		counts[sim.state.players[id].role] += 1
	_check(sim.state.players[1].role == Puzzle.ROLE_SURGE, "Player 1 should be surge")
	_check(sim.state.players[2].role == Puzzle.ROLE_FLARE, "Player 2 should be flare")
	_check(sim.state.players[3].role == Puzzle.ROLE_SIPHON, "Player 3 should be siphon")
	_check(counts.surge >= 3 and counts.flare >= 1 and counts.siphon >= 1, "Expected balanced 3-role split, got %s" % [counts])

	# Hub-only role switching: move player 1 onto the Siphon bud inside hub and press E (link).
	var p1: Dictionary = sim.state.players[1]
	p1.pos = sim.state.puzzle.role_buds[2].pos
	sim.step(1.0 / 60.0, {1: {"move": Vector2.ZERO, "link": 1, "depth": 2, "flash": 1, "press": 0, "recall": 0}})
	_check(p1.role == Puzzle.ROLE_SIPHON, "Pressing E on Siphon bud inside hub should switch role to siphon")
	_check(p1.max_light == Puzzle.SIPHON_LIGHT_MAX, "Switching to siphon should grant large light tank")
	_check(p1.z == Habitat.MID, "Depth should remain locked to MID in puzzle mode")

	# Outside hub, pressing E cannot switch role.
	p1.pos = Vector2(1800.0, 1200.0)
	sim.step(1.0 / 60.0, {1: {"move": Vector2.ZERO, "link": 2, "depth": 0, "flash": 0, "press": 0, "recall": 0}})
	_check(p1.role == Puzzle.ROLE_SIPHON, "Role should not change outside hub")


func _test_light_ecology_and_siphon() -> void:
	var sim := Pond.new()
	sim.start_puzzle(1, 6, 7)
	sim.add_player(1, Puzzle.ROLE_SURGE)
	sim.add_player(2, Puzzle.ROLE_SIPHON)
	var p1: Dictionary = sim.state.players[1]
	var p2: Dictionary = sim.state.players[2]

	# Place surge outside hub with tiny light -> drains to 0 -> becomes dormant.
	p1.pos = Vector2(-1200.0, 0.0)
	p1.light = 0.5
	p2.pos = Vector2(2000.0, 0.0)
	for _t in 90:
		sim.step(1.0 / 60.0, {1: {"move": Vector2.RIGHT, "depth": 0, "flash": 0, "press": 0, "recall": 0}})
	_check(p1.dormant == true, "Surge at 0 light should enter dormant state")

	# Siphon swims next to dormant Surge and revives them via light transfer!
	p2.pos = p1.pos + Vector2(120.0, 0.0)
	p2.light = 200.0
	for _t in 60:
		sim.step(1.0 / 60.0, {})
	_check(p1.dormant == false and p1.light > 15.0, "Siphon proximity should recharge and wake dormant Surge, light=%.1f" % p1.light)
	_check(p2.light < 200.0, "Siphon should spend its stored light when transferring")

	# Ostracod bloom recharge depletes bloom biomass.
	var bloom: Dictionary = sim.state.puzzle.blooms[0]
	p1.pos = bloom.pos
	p1.light = 40.0
	var start_charge: float = bloom.charge
	for _t in 30:
		sim.step(1.0 / 60.0, {})
	_check(p1.light > 50.0 and bloom.charge < start_charge, "Eating Ostracod bloom should boost light and reduce charge")

	# Abyssal vent recharge.
	var vent: Dictionary = sim.state.puzzle.light_sources[2]
	p1.pos = vent.pos
	p1.light = 30.0
	for _t in 60:
		sim.step(1.0 / 60.0, {})
	_check(p1.light > 55.0, "Abyssal vent should recharge light rapidly")

	# Backspace respawn returns dormant swimmer to Central Sanctuary.
	p1.pos = Vector2(2200.0, 1200.0)
	p1.light = 0.0
	p1.dormant = true
	sim.step(1.0 / 60.0, {1: {"move": Vector2.ZERO, "respawn": 1, "depth": 0, "flash": 0, "press": 0, "recall": 0}})
	_check(Puzzle.in_hub(sim.state.puzzle, p1.pos) and not p1.dormant, "Respawn should bud player back in Central Sanctuary")


func _test_push_asymmetry_and_torque() -> void:
	var surge_disp := _measure_push(Puzzle.ROLE_SURGE)
	var flare_disp := _measure_push(Puzzle.ROLE_FLARE)
	_check(surge_disp > 18.0, "Surge should meaningfully move Grand Relic, got %.2f" % surge_disp)
	_check(surge_disp > flare_disp * 4.0, "Surge (%.2f) should push much harder than Flare (%.2f)" % [surge_disp, flare_disp])

	var sim := Pond.new()
	sim.start_puzzle(1, 6, 7)
	sim.add_player(1, Puzzle.ROLE_SURGE)
	var piece: Dictionary = sim.state.puzzle.piece
	piece.angle = 0.0
	var crossbar: Vector4 = Puzzle.world_capsules(piece)[0]
	sim.state.players[1].pos = Vector2(crossbar.x - 62.0, crossbar.y)
	for _t in 90:
		sim.step(1.0 / 60.0, {1: {"move": Vector2.RIGHT, "depth": 0, "flash": 0, "press": 0, "recall": 0}})
	_check(absf(piece.angle) > 0.12, "Off-center push should rotate relic, angle=%.3f" % piece.angle)


func _measure_push(role: String) -> float:
	var sim := Pond.new()
	sim.start_puzzle(1, 6, 7)
	sim.add_player(1, role)
	var piece: Dictionary = sim.state.puzzle.piece
	piece.angle = 0.0
	var start_x: float = piece.pos.x
	sim.state.players[1].pos = piece.pos + Vector2(-95.0, 0.0)
	for _t in 90:
		sim.step(1.0 / 60.0, {1: {"move": Vector2.RIGHT, "depth": 0, "flash": 0, "press": 0, "recall": 0}})
	return piece.pos.x - start_x


func _test_universal_linking_rope_and_cable() -> void:
	var sim := Pond.new()
	sim.start_puzzle(1, 6, 7)
	sim.add_player(1, Puzzle.ROLE_SURGE)
	sim.add_player(2, Puzzle.ROLE_SIPHON)
	var p1: Dictionary = sim.state.players[1]
	var p2: Dictionary = sim.state.players[2]
	var relic: Dictionary = Puzzle.find_relic(sim.state.puzzle, "west_key")

	# Latch Surge onto west_key relic and pull LEFT to tow it!
	var start_x: float = relic.pos.x
	p1.pos = relic.pos + Vector2(-90.0, 0.0)
	p2.pos = Vector2(2000.0, 1200.0)
	sim.step(1.0 / 60.0, {1: {"move": Vector2.LEFT, "link": 1, "depth": 0, "flash": 0, "press": 0, "recall": 0}})
	_check(p1.link_kind == "relic" and p1.link_target == "west_key", "Player 1 should latch onto west_key")
	for _t in 90:
		sim.step(1.0 / 60.0, {1: {"move": Vector2.LEFT, "link": 1, "depth": 0, "flash": 0, "press": 0, "recall": 0}})
	_check(relic.pos.x < start_x - 20.0, "Linked Surge should tow relic left, dx=%.2f" % (relic.pos.x - start_x))

	# Detach with E again.
	sim.step(1.0 / 60.0, {1: {"move": Vector2.ZERO, "link": 2, "depth": 0, "flash": 0, "press": 0, "recall": 0}})
	_check(p1.link_kind == "", "Pressing E again should detach link")

	# Player-to-player link conducts light like a living power cable!
	p1.pos = Vector2(-1100.0, -500.0)
	p2.pos = p1.pos + Vector2(85.0, 0.0)
	p1.light = 30.0
	p2.light = 220.0
	sim.step(1.0 / 60.0, {1: {"move": Vector2.ZERO, "link": 3, "depth": 0, "flash": 0, "press": 0, "recall": 0}})
	_check(p1.link_kind == "player" and int(p1.link_target) == 2, "Player 1 should link to Player 2")
	for _t in 60:
		sim.step(1.0 / 60.0, {})
	_check(p1.light > 55.0, "Linked player chain should conduct light to Surge, light=%.1f" % p1.light)


func _test_slots_angle_and_gate_unlock() -> void:
	var sim := Pond.new()
	sim.start_puzzle(1, 6, 7)
	var puz: Dictionary = sim.state.puzzle
	var west_key := Puzzle.find_relic(puz, "west_key")
	var west_slot: Dictionary = puz.slots[1]

	# Wrong angle should NOT lock the slot.
	west_key.pos = west_slot.pos
	west_key.angle = west_slot.angle + 1.4
	for _t in 90:
		sim.step(1.0 / 60.0, {})
	_check(not west_slot.locked, "Misaligned relic angle must not lock carved stone slot")
	_check(not puz.gates["gate_east_shortcut"].open, "Gate must stay closed until sub-relic is seated")

	# Aligned position + angle locks west_key and opens gate_east_shortcut!
	west_key.angle = west_slot.angle
	for _t in 90:
		sim.step(1.0 / 60.0, {})
	_check(west_slot.locked and west_key.locked, "Aligned west_key should lock into carved slot")
	_check(puz.gates["gate_east_shortcut"].open == true, "Locking west_key should open gate_east_shortcut")

	# Align Grand Relic in Central Sanctuary Grand Socket to win!
	var grand := Puzzle.find_relic(puz, "grand")
	var grand_slot: Dictionary = puz.slots[0]
	grand.pos = grand_slot.pos
	grand.angle = grand_slot.angle
	for _t in 90:
		sim.step(1.0 / 60.0, {})
	_check(puz.solved == true and puz.reset_timer > 0.0, "Seating Grand Relic in Central Socket should solve puzzle")
