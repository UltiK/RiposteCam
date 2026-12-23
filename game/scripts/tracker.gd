extends Node
## Reçoit la visée et les tirs du programme de suivi (UDP local). Sans suivi, la souris prend le relais.

signal shot(info: Dictionary)      # pos (0..1), valid, time (s, horloge du jeu), trace [[dt, x, y]]
signal message(m: Dictionary)

var aim := Vector2(0.5, 0.5)
var valid := false
var status := {}
var connected := false
var _rx := PacketPeerUDP.new()
var _tx := PacketPeerUDP.new()
var simulated := -1.0              # horloge imposée par les essais image par image
var _last_packet := -10.0
var _mouse_trace: Array = []

func _ready() -> void:
	process_priority = -100
	if _rx.bind(5005, "127.0.0.1") != OK:
		push_warning("Port 5005 occupé : suivi indisponible")
	_tx.set_dest_address("127.0.0.1", 5006)

func now() -> float:
	return simulated if simulated >= 0.0 else Time.get_ticks_usec() / 1e6

func send(m: Dictionary) -> void:
	_tx.put_packet(JSON.stringify(m).to_utf8_buffer())

func _process(_d: float) -> void:
	while _rx.get_available_packet_count() > 0:
		var m = JSON.parse_string(_rx.get_packet().get_string_from_utf8())
		if m is Dictionary:
			if not connected:
				connected = true
				Session.send_screen()
			_last_packet = now()
			_handle(m)
	if connected and now() - _last_packet > 2.0:
		connected = false
		status = {}
	if not connected:
		aim = get_viewport().get_mouse_position() / get_viewport().get_visible_rect().size
		valid = true
		_mouse_trace.append([now(), aim.x, aim.y])
		while _mouse_trace.size() > 0 and now() - _mouse_trace[0][0] > 1.2:
			_mouse_trace.pop_front()

func _handle(m: Dictionary) -> void:
	match m.get("type", ""):
		"aim":
			valid = m.valid
			if valid:
				aim = Vector2(m.x, m.y)
		"shot":
			var info := {"valid": m.valid, "time": now() - float(m.age), "trace": m.get("trace", []), "pos": Vector2(-9, -9)}
			if m.valid:
				info.pos = Vector2(m.x, m.y)
			shot.emit(info)
		"status":
			status = m
	message.emit(m)

func _unhandled_input(e: InputEvent) -> void:
	if connected or not (e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT):
		return
	var t := now()
	var tr := []
	for p in _mouse_trace:
		tr.append([p[0] - t, p[1], p[2]])
	shot.emit({"valid": true, "time": t, "trace": tr, "pos": e.position / get_viewport().get_visible_rect().size})
