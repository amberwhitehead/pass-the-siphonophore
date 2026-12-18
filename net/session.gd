extends Node
## The host owns the simulation. Guests send inputs, the host broadcasts snapshots.
## No connection is made until host_room() or join_room() is explicitly requested.

signal player_joined(id: int)
signal player_left(id: int)
signal input_received(id: int, command: Dictionary)
signal state_received(state: Dictionary)
signal pond_packet_received(packet: Dictionary)
signal reset_session()

# Bump this for incompatible snapshots, inputs or level changes.
const BUILD := "siphonophore_6"
const DEFAULT_URL := "ws://127.0.0.1:9080"
const TIMEOUT_MS := 8000
const MAX_FRAME := 256 * 1024

var local_id: int = 1
var role: String = "solo"
var player_role: String = "surge"
var code: String = ""
var status: String = ""

var _socket: WebSocketPeer
var _request := ""
var _started := 0


func host_room(url: String = DEFAULT_URL) -> void:
	_connect_room(url, "HOST " + BUILD)


func join_pond(url: String = "") -> void:
	var target := url.strip_edges() if not url.strip_edges().is_empty() else default_pond_url()
	_connect_room(target, "POND_JOIN " + BUILD)


static func default_pond_url() -> String:
	if OS.has_feature("web"):
		var proto: String = str(JavaScriptBridge.eval("window.location.protocol"))
		var host: String = str(JavaScriptBridge.eval("window.location.host"))
		if not host.is_empty() and host != "null":
			if host.ends_with(":9176"):
				return "ws://127.0.0.1:9080"
			var ws_proto := "wss://" if proto == "https:" else "ws://"
			return ws_proto + host + "/ws"
	return DEFAULT_URL


func join_room(url: String, room: String) -> void:
	room = room.strip_edges().to_upper()
	if room.length() != 5 or not room.is_valid_identifier():
		status = "Enter a five-letter room code"
		return
	_connect_room(url, "JOIN %s %s" % [BUILD, room])


func leave() -> void:
	_end("")


func send_input(command: Dictionary) -> void:
	if role == "guest" or role == "pond":
		_send(command)


func send_state(state: Dictionary) -> void:
	if role == "host":
		_send(state)


func _send(value: Dictionary) -> void:
	if _socket.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return
	if _socket.get_current_outbound_buffered_amount() < MAX_FRAME:
		_socket.put_packet(var_to_bytes(value))


func _connect_room(url: String, request: String) -> void:
	if _socket != null:
		leave()
	_socket = WebSocketPeer.new()
	_socket.inbound_buffer_size = MAX_FRAME * 2
	_socket.outbound_buffer_size = MAX_FRAME * 2
	_request = request
	role = "connecting"
	status = "Connecting…"
	_started = Time.get_ticks_msec()
	if _socket.connect_to_url(url.strip_edges()) != OK:
		_end("Could not connect to relay")


func _process(_delta: float) -> void:
	if _socket == null:
		return
	_socket.poll()
	if role == "connecting" and Time.get_ticks_msec() - _started > TIMEOUT_MS:
		_end("Relay timed out")
		return
	match _socket.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			if not _request.is_empty():
				_socket.send_text(_request)
				_request = ""
			while _socket != null and _socket.get_available_packet_count() > 0:
				var packet := _socket.get_packet()
				if _socket.was_string_packet():
					_control(packet.get_string_from_utf8())
				elif packet.size() <= MAX_FRAME:
					_receive(packet)
		WebSocketPeer.STATE_CLOSED:
			var reason := _socket.get_close_reason()
			if reason.is_empty():
				reason = "Relay unavailable" if role == "connecting" else "Lost connection"
			_end(reason)


func _control(text: String) -> void:
	var fields := text.split(" ", false)
	if fields.size() == 3 and fields[0] == "ROOM" and role == "connecting":
		code = fields[1]
		local_id = fields[2].to_int()
		role = "host" if local_id == 1 else "guest"
		status = "Room " + code
	elif fields.size() == 3 and fields[0] == "POND" and role == "connecting":
		local_id = fields[1].to_int()
		player_role = fields[2]
		code = "LIVE"
		role = "pond"
		status = "Connected (%s)" % player_role
	elif fields.size() == 2 and role == "host":
		if fields[0] == "JOIN":
			player_joined.emit(fields[1].to_int())
		elif fields[0] == "LEFT":
			player_left.emit(fields[1].to_int())


func _receive(packet: PackedByteArray) -> void:
	# bytes_to_var does not instantiate objects. Never enable object decoding.
	if role == "host" and packet.size() >= 8:
		var command: Variant = bytes_to_var(packet.slice(4))
		if command is Dictionary and _valid_input(command):
			input_received.emit(packet.decode_u32(0), command)
	elif role == "guest" and packet.size() >= 4:
		var state: Variant = bytes_to_var(packet)
		if state is Dictionary:
			state_received.emit(state)
	elif role == "pond" and packet.size() >= 4:
		var msg: Variant = bytes_to_var(packet)
		if msg is Dictionary:
			pond_packet_received.emit(msg)


func _valid_input(cmd: Dictionary) -> bool:
	return valid_input(cmd)


static func valid_input(cmd: Dictionary) -> bool:
	for key in ["press", "target", "flash", "depth", "recall"]:
		if not cmd.get(key) is int or cmd[key] < -2147483648 or cmd[key] > 2147483647:
			return false
	for opt_key in ["link", "respawn"]:
		if cmd.has(opt_key):
			if not cmd[opt_key] is int or cmd[opt_key] < -2147483648 or cmd[opt_key] > 2147483647:
				return false
	if not cmd.get("down") is bool or not cmd.get("signal_on") is bool:
		return false
	if not cmd.get("move") is Vector2 or not cmd.get("aim") is Vector2:
		return false
	return cmd.move.length_squared() <= 1.001 and cmd.aim.length_squared() <= 1.0e12


func _end(message: String) -> void:
	var active := role == "host" or role == "guest" or role == "pond"
	if _socket != null and _socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_socket.close()
	_socket = null
	status = message
	local_id = 1
	code = ""
	role = "solo"
	if active:
		reset_session.emit()


func _exit_tree() -> void:
	if _socket != null:
		_socket.close()
