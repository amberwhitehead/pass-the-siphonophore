extends Control
## Gameplay shows depth and menu icons. The field guide lists controls on demand.
const BASE = preload("res://fonts/Manrope.ttf")
const ICE = Color("edfdff")
const MINT = Color("6df7e6")
const GOLD = Color("ffd66b")
const EMERALD = Color("5effa8")
const CORAL = Color("ff7676")
const FAINT = Color("b6d3e1")
const GLASS = Color("021326ad")
const HAIR = Color("b1fafa28")
const LEVELS = ["Low", "Mid", "High"]
var game
var panel := ""
var muted := false
var z := 1
var options: Control
var cards: Control
var entry: LineEdit
var address: LineEdit
var previous := ""
var bold := FontVariation.new()
var medium := FontVariation.new()
var buttons := {}
var boxes := {}
var guide_depth: Label
var connected := false


func _ready():
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bold.base_font = BASE
	medium.base_font = BASE
	# Integer OpenType tag for the weight axis.
	bold.variation_opentype = {2003265652: 690}
	medium.variation_opentype = {2003265652: 540}
	options = Control.new()
	add_child(options)
	options.mouse_filter = MOUSE_FILTER_IGNORE
	options.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(_layout)
	_layout()


func _box(fill: Color, line: Color = Color.TRANSPARENT, rad := 18) -> StyleBoxFlat:
	var key := [fill, line, rad]
	if boxes.has(key):
		return boxes[key]
	var b = StyleBoxFlat.new()
	b.bg_color = fill
	b.border_color = line
	b.set_border_width_all(1)
	b.set_corner_radius_all(rad)
	boxes[key] = b
	return b


func _btn(parent: Control, rect: Rect2, label: String, fn: Callable, major := false) -> Button:
	var button = Button.new()
	button.text = label
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_override("font", bold)
	button.add_theme_font_size_override("font_size", 17)
	button.add_theme_color_override("font_color", Color("012731") if major else ICE)
	for what in ["hover", "pressed"]:
		button.add_theme_color_override(
			"font_" + what + "_color", Color("042330") if major else Color.WHITE
		)
	button.add_theme_stylebox_override("normal", _box(MINT if major else GLASS, HAIR, 22))
	button.add_theme_stylebox_override(
		"hover", _box(Color("b4fff5") if major else Color("16465b"), MINT, 22)
	)
	button.add_theme_stylebox_override(
		"pressed", _box(Color("66dccf") if major else Color("0d344c"), MINT, 22)
	)
	parent.add_child(button)
	button.position = rect.position
	button.size = rect.size
	button.pressed.connect(fn)
	return button


func _layout():
	if not is_instance_valid(options):
		return
	for b in options.get_children():
		b.queue_free()
	var w := size.x - 30.
	buttons.help = _btn(options, Rect2(w - 48, 28, 48, 48), "?", func(): show_panel("help"))
	buttons.sound = _btn(options, Rect2(w - 106, 28, 48, 48), "", toggle_sound)
	buttons.room = _btn(options, Rect2(w - 164, 28, 48, 48), "", func(): show_panel("room"))
	buttons.help.tooltip_text = "Field guide  ·  H"
	buttons.sound.tooltip_text = "Toggle audio  ·  M"
	buttons.room.tooltip_text = "Co-op"
	for key in ["sound", "room"]:
		var b: Button = buttons[key]
		b.draw.connect(_symbol.bind(key, b))
	if panel != "":
		show_panel(panel)


func _symbol(key: String, b: Button):
	if key == "room":
		var pos := Vector2(19, 22)
		for i in [1, 0]:
			var a := pos + Vector2(i * 10, i * -1)
			b.draw_circle(a + Vector2(0, -3), 4.4, ICE, false, 1.75, true)
			b.draw_arc(a + Vector2(0, 10), 7., PI, TAU, 20, ICE, 1.8, true)
		if connected:
			b.draw_circle(Vector2(41, 7), 5., MINT, true, -1., true)
	else:
		b.draw_polyline(
			PackedVector2Array(
				[
					Vector2(14, 21),
					Vector2(18, 21),
					Vector2(24, 16),
					Vector2(24, 32),
					Vector2(18, 27),
					Vector2(14, 27),
					Vector2(14, 21)
				]
			),
			ICE,
			1.9,
			true
		)
		if muted:
			b.draw_line(Vector2(29, 21), Vector2(35, 27), ICE, 1.75, true)
			b.draw_line(Vector2(29, 27), Vector2(35, 21), ICE, 1.75, true)
		else:
			for r in [6, 10]:
				b.draw_arc(Vector2(23, 24), r, -.82, .82, 16, ICE, 1.8, true)


func toggle_sound():
	muted = not muted
	game.choir.set_muted(muted)
	buttons.sound.queue_redraw()


func _label(at: Vector2, txt: String, pts: int, color: Color = ICE, heavy := false):
	var lab := Label.new()
	lab.text = txt
	lab.position = at
	lab.add_theme_font_override("font", bold if heavy else medium)
	lab.add_theme_font_size_override("font_size", pts)
	lab.add_theme_color_override("font_color", color)
	cards.add_child(lab)
	return lab


func _field(at: Vector2, width: float, placeholder: String) -> LineEdit:
	var field := LineEdit.new()
	field.position = at
	field.size = Vector2(width, 48)
	field.placeholder_text = placeholder
	field.add_theme_font_override("font", medium)
	field.add_theme_font_size_override("font_size", 18)
	field.add_theme_color_override("font_color", ICE)
	var box := _box(Color("06182c"), HAIR, 12)
	box.content_margin_left = 15.
	field.add_theme_stylebox_override("normal", box)
	field.add_theme_stylebox_override("focus", _box(Color.TRANSPARENT, MINT, 12))
	cards.add_child(field)
	return field


func show_panel(which: String):
	if cards:
		cards.get_parent().queue_free()
		cards = null
	panel = which
	previous = game.session.role
	options.visible = panel == ""
	if panel == "":
		return
	var veil := ColorRect.new()
	veil.color = Color("000815ae")
	add_child(veil)
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	veil.gui_input.connect(
		func(e):
			if e is InputEventMouseButton and e.pressed and e.button_index == 1:
				show_panel("")
	)
	cards = Panel.new()
	veil.add_child(cards)
	cards.add_theme_stylebox_override("panel", _box(Color("092135fa"), HAIR, 32))
	cards.size = Vector2(620, 512 if panel == "help" else 418)
	cards.position = (size - cards.size) * .5
	_btn(cards, Rect2(535, 32, 48, 48), "×", func(): show_panel(""))
	_label(Vector2(40, 34), "Field guide" if panel == "help" else "Co-op", 32, ICE, true)
	if panel == "help":
		guide_depth = _label(Vector2(352, 46), LEVELS[z] + " depth", 16, FAINT)
		guide_depth.size.x = 159
		guide_depth.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		var actions = [
			["W A S D", "Swim. Push or pull relics into matching carved slots."],
			["Space", "Tap to ping. Hold to glow and signal allies."],
			["E", "Link to a relic or swimmer (or switch role in hub)."],
			["Surge", "Strong push & pull, tight vision, high light burn."],
			["Flare", "Wide view of the cavern, bright pings to guide allies."],
			["Siphon", "Large light tank. Harvest sun/blooms/vents & refuel."],
			["Backspace", "Bud back at the Central Sanctuary if dormant."]
		]
		for i in actions.size():
			_label(Vector2(41, 106 + i * 39), actions[i][0], 18, MINT, true)
			_label(Vector2(171, 106 + i * 39), actions[i][1], 17)
		_label(
			Vector2(41, 389),
			"Bring the Grand Relic to the Central Sanctuary socket to win.",
			16,
			FAINT
		)
		if game.session.role == "solo":
			_btn(
				cards,
				Rect2(40, 435, 240, 46),
				"Reset pond",
				func():
					show_panel("")
					game._reset()
			)
			_btn(cards, Rect2(300, 435, 280, 46), "Back to the water", func(): show_panel(""), true)
		else:
			_btn(cards, Rect2(40, 435, 540, 46), "Back to the water", func(): show_panel(""), true)
	else:
		var net = game.session
		if net.role in ["solo", "connecting"]:
			_label(Vector2(41, 92), "Server / relay address", 16, MINT, true)
			address = _field(Vector2(40, 120), 540, "ws://127.0.0.1:9080")
			address.text = net.default_pond_url()
			_btn(cards, Rect2(40, 182, 540, 46), "Join live pond", func(): net.join_pond(address.text), true)
			_btn(cards, Rect2(40, 238, 260, 44), "Host private room", func(): game.host_room(address.text))
			entry = _field(Vector2(314, 238), 152, "Code")
			entry.max_length = 5
			var join = func(): net.join_room(address.text, entry.text)
			entry.text_submitted.connect(func(_s): join.call())
			_btn(cards, Rect2(476, 238, 104, 44), "Join", join)
			var msg = _label(Vector2(41, 312), "", 16, FAINT)
			msg.name = "Status"
		elif net.role == "pond":
			_label(Vector2(41, 105), "LIVE POND", 15, MINT, true)
			_label(Vector2(39, 137), net.player_role.to_upper(), 44, GOLD if net.player_role == "flare" else MINT, true)
			_label(
				Vector2(41, 224),
				"Connected to the shared colony pond.\nUse Space to glow and coordinate with other swimmers.",
				18,
				FAINT
			)
			_btn(cards, Rect2(40, 330, 245, 48), "Disconnect", net.leave)
			_btn(cards, Rect2(301, 330, 278, 48), "Resume", func(): show_panel(""), true)
		else:
			_label(Vector2(41, 105), "ROOM CODE", 15, MINT, true)
			_label(Vector2(39, 137), net.code, 52, ICE, true)
			_label(
				Vector2(41, 235),
				"Share the code with players on the same relay.\nThe room closes when the host leaves.",
				18,
				FAINT
			)
			_btn(cards, Rect2(40, 330, 245, 48), "Leave room", net.leave)
			_btn(cards, Rect2(301, 330, 278, 48), "Resume", func(): show_panel(""), true)


func hit_ui(pt: Vector2) -> bool:
	if panel != "":
		return true
	if not options.visible:
		return false
	for key in buttons:
		if buttons[key].get_rect().has_point(pt):
			return true
	return false


func refresh(s: Dictionary, id: int):
	var fading := smoothstep(.0, .60, game.view.closeup) if panel == "" else 0.
	modulate.a = 1. - fading
	options.visible = panel == "" and fading < .99
	var net = game.session
	if panel == "room":
		if net.role != previous and net.role != "connecting":
			show_panel("room")
		if cards.has_node("Status"):
			cards.get_node("Status").text = (
				net.status if net.status else "Host here and join from a second window on this computer."
			)
	if connected != (net.code != ""):
		connected = not net.code.is_empty()
		buttons.room.queue_redraw()
	z = s.players[id].z
	if panel == "help":
		guide_depth.text = LEVELS[z] + " depth"
	queue_redraw()


func _draw():
	if not game or not game.started or panel != "":
		return
	var s: Dictionary = game.sim.state
	if s.has("puzzle"):
		_draw_puzzle_hud(s)
		return
	# Match the three planes spatially. The guide names the active one.
	var mid := Vector2(size.x - 54., size.y * .5)
	draw_style_box(_box(Color("02132b63"), HAIR, 19), Rect2(mid - Vector2(19, 52), Vector2(38, 104)))
	draw_line(mid - Vector2(0, 32), mid + Vector2(0, 32), Color(FAINT, .44), 1.5, true)
	for i in 3:
		var pt := mid + Vector2(0, 32 * (1 - i))
		if i == z:
			draw_circle(pt, 11., Color(MINT, .14))
			draw_circle(pt, 9., MINT, false, 1.4, true)
		draw_circle(pt, 4.5 if i == z else 3., MINT if i == z else FAINT, true, -1., true)


func _draw_puzzle_hud(s: Dictionary):
	var puz: Dictionary = s.puzzle
	var me: Dictionary = s.players.get(game.session.local_id, {})
	var role: String = me.get("role", "surge")
	var accent: Color = GOLD if role == "flare" else (EMERALD if role == "siphon" else MINT)
	var role_name := role.to_upper()
	var dormant: bool = me.get("dormant", false)
	var light_val: float = float(me.get("light", 100.0))
	var max_l: float = maxf(1.0, float(me.get("max_light", 100.0)))
	var light_frac := clampf(light_val / max_l, 0.0, 1.0)

	var open_gates := 0
	var total_gates := 0
	for g: Dictionary in puz.get("gates", {}).values():
		total_gates += 1
		if g.get("open", false):
			open_gates += 1

	var remaining := maxf(0.0, float(puz.duration) - float(puz.elapsed))
	var mins := int(remaining) / 60
	var secs := int(remaining) % 60
	var meta := "Puzzle #%d  ·  %d online  ·  Gates %d/%d  ·  %02d:%02d" % [
		int(puz.id), s.players.size(), open_gates, total_gates, mins, secs
	]

	var prompt := "E to link (rope/cable) · Space to ping"
	if dormant:
		prompt = "DORMANT · Wait for Siphon or press Backspace"
	elif not String(me.get("link_kind", "")).is_empty():
		prompt = "LINKED · Press E to detach"
	elif puz.has("hub") and me.has("pos") and me.pos.distance_to(puz.hub.pos) <= float(puz.hub.radius):
		for bud: Dictionary in puz.get("role_buds", []):
			if me.pos.distance_to(bud.pos) <= float(bud.radius) + 42.0:
				prompt = "Press E to become %s" % String(bud.role).to_upper()
				break

	var box_rect := Rect2(26, 24, 396, 108)
	draw_style_box(_box(GLASS, HAIR, 18), box_rect)
	draw_circle(Vector2(48, 48), 6.0, CORAL if dormant else accent, true, -1.0, true)
	draw_string(bold, Vector2(64, 54), role_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, CORAL if dormant else accent)
	draw_string(medium, Vector2(166, 54), "Light %d/%d" % [int(round(light_val)), int(round(max_l))], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, FAINT)

	# Light energy bar
	var bar_bg := Rect2(42, 66, 360, 8)
	draw_rect(bar_bg, Color("061c2e"), true)
	var bar_col := CORAL if (dormant or light_frac < 0.22) else (GOLD if light_frac < 0.45 else accent)
	draw_rect(Rect2(42, 66, 360.0 * light_frac, 8), bar_col, true)

	draw_string(medium, Vector2(42, 95), prompt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, CORAL if dormant else ICE)
	draw_string(medium, Vector2(42, 118), meta, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, FAINT)

	# Draw subtle role shrine labels & glowing "Press E to change role" prompt when over/hovering a shrine.
	if puz.has("hub") and me.has("pos") and me.pos.distance_to(puz.hub.pos) <= float(puz.hub.radius) + 260.0:
		var pointer_w: Vector2 = game.view.world(get_viewport().get_mouse_position())
		for bud: Dictionary in puz.get("role_buds", []):
			var bs: Vector2 = game.view.screen(bud.pos)
			var bcol: Color = GOLD if bud.role == "flare" else (EMERALD if bud.role == "siphon" else MINT)
			var near_player: bool = me.pos.distance_to(bud.pos) <= float(bud.radius) + 46.0
			var mouse_over: bool = pointer_w.distance_to(bud.pos) <= float(bud.radius) + 32.0
			var label_y: float = bs.y + float(bud.radius) * float(game.view.zoom) * 0.92 + 16.0
			draw_string(bold, Vector2(bs.x - 60, label_y), String(bud.role).to_upper(), HORIZONTAL_ALIGNMENT_CENTER, 120, 13, Color(bcol, 0.92))
			if near_player or mouse_over:
				var lore := {
					"surge": "The muscle in the dark — move stone, follow the flare.",
					"flare": "The eyes of the deep — see the whole reef, call them home.",
					"siphon": "The pulse that feeds — gather the glow, keep the colony alive.",
				}
				var poetic: String = lore.get(String(bud.role), "")
				var prompt_txt := "Press E to change role"
				var py: float = bs.y - float(bud.radius) * float(game.view.zoom) * 1.05 - 14.0
				if not poetic.is_empty():
					draw_string(medium, Vector2(bs.x - 240, py - 24.0), poetic, HORIZONTAL_ALIGNMENT_CENTER, 480, 14, Color(bcol, 0.92))
				# Soft bioluminescent text glow (multi-offset translucent halo + crisp core)
				for ofs in [Vector2(-1.5, 0), Vector2(1.5, 0), Vector2(0, -1.5), Vector2(0, 1.5)]:
					draw_string(bold, Vector2(bs.x - 130, py) + ofs, prompt_txt, HORIZONTAL_ALIGNMENT_CENTER, 260, 15, Color(bcol, 0.35))
				draw_string(bold, Vector2(bs.x - 130, py), prompt_txt, HORIZONTAL_ALIGNMENT_CENTER, 260, 15, ICE)

	if puz.get("solved", false):
		var banner := Rect2(size.x * 0.5 - 230.0, 28.0, 460.0, 62.0)
		draw_style_box(_box(Color("0a2834e0"), GOLD, 22), banner)
		var title := "GRAND RELIC SEATED — PUZZLE #%d SOLVED!" % int(puz.id)
		var sub := "Next expedition in %ds" % ceili(float(puz.get("reset_timer", 0.0)))
		draw_string(bold, Vector2(banner.position.x, 56), title, HORIZONTAL_ALIGNMENT_CENTER, banner.size.x, 18, GOLD)
		draw_string(medium, Vector2(banner.position.x, 78), sub, HORIZONTAL_ALIGNMENT_CENTER, banner.size.x, 14, ICE)
