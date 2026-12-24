extends Node
## Reçoit la visée et les tirs du programme de suivi (UDP local). Sans suivi, la souris prend le relais.
## Un fil à part écoute le réseau : la détonation part dès l'annonce du tir, même si une image est en cours de calcul.

signal bang                        # le coup part : éclair, sans attendre de savoir où il va
signal shot(info: Dictionary)      # 30 à 50 ms plus tard : pos (0..1), valid, time (s, horloge du jeu), trace [[dt, x, y]]
signal reload                      # chargeur changé, vu par la caméra
signal click                       # détente pressée, chargeur vide : ni bang ni shot
signal message(m: Dictionary)

const SMOOTH := 0.012              # s, fond les corrections de la visée affichée
var aim := Vector2(0.5, 0.5)
var valid := false
var leaning := false               # arme penchée : changement de chargeur probable
var dry := false                   # chargeur vide, ou rechargement en cours
var status := {}
var connected := false
var simulated := -1.0              # horloge imposée par les essais image par image
var _rx := PacketPeerUDP.new()
var _tx := PacketPeerUDP.new()
var _thread := Thread.new()
var _lock := Mutex.new()
var _inbox := []                    # [paquet, instant d'arrivée]
var _stop := false
var _banged := -10.0
var _blank := false                # la dernière pression était à vide
var _last_packet := -10.0
var _target := Vector2(0.5, 0.5)
var _mouse_trace: Array = []

func _ready() -> void:
	process_priority = -100
	_tx.set_dest_address("127.0.0.1", 5006)
	if _rx.bind(5005, "127.0.0.1") == OK:
		_thread.start.call_deferred(_listen, Thread.PRIORITY_HIGH)      # une fois Sons prêt
	else:
		push_warning("Port 5005 occupé : suivi indisponible")

func _exit_tree() -> void:
	_stop = true
	if _thread.is_started():
		_thread.wait_to_finish()

func _listen() -> void:
	while not _stop:
		while _rx.get_available_packet_count() > 0:
			var raw := _rx.get_packet()
			if raw.size() < 60 and raw.get_string_from_utf8().contains("\"bang\""):
				_banged = now()
				if not dry:
					Sons.shot()
			_lock.lock()
			_inbox.append([raw, now()])
			_lock.unlock()
		OS.delay_usec(300)

func now() -> float:
	return simulated if simulated >= 0.0 else Time.get_ticks_usec() / 1e6

func send(m: Dictionary) -> void:
	_tx.put_packet(JSON.stringify(m).to_utf8_buffer())

func _process(d: float) -> void:
	_lock.lock()
	var got := _inbox
	_inbox = []
	_lock.unlock()
	for p in got:
		var m = JSON.parse_string(p[0].get_string_from_utf8())
		if m is Dictionary:
			if not connected:
				connected = true
				Session.send_screen()
			_last_packet = now()
			_handle(m, p[1])
	if connected and now() - _last_packet > 2.0:
		connected = false
		leaning = false
		status = {}
	if connected and valid:
		aim = aim.lerp(_target, 1.0 - exp(-d / SMOOTH))
	if not connected:
		aim = get_viewport().get_mouse_position() / get_viewport().get_visible_rect().size
		valid = true
		_mouse_trace.append([now(), aim.x, aim.y])
		while _mouse_trace.size() > 0 and now() - _mouse_trace[0][0] > 1.2:
			_mouse_trace.pop_front()

## at : arrivée du message, à la même horloge que now().
func _handle(m: Dictionary, at: float) -> void:
	match m.get("type", ""):
		"aim":
			if m.valid:
				_target = Vector2(m.x, m.y)
				if not valid:
					aim = _target
			valid = m.valid
			leaning = m.get("leaning", false)
		"reload":
			reload.emit()
		"bang":
			_pull()
		"shot":
			if now() - _banged > 0.3:      # annonce perdue
				_go_off()
			if _blank:
				return
			var info := {"valid": m.valid, "time": at - float(m.age), "trace": m.get("trace", []), "pos": Vector2(-9, -9)}
			if m.valid:
				info.pos = Vector2(m.x, m.y)
			shot.emit(info)
		"status":
			status = m
	message.emit(m)

func _go_off() -> void:
	if not dry:
		Sons.shot()
	_pull()

func _pull() -> void:
	_blank = dry
	if dry:
		click.emit()
	else:
		bang.emit()

func _unhandled_input(e: InputEvent) -> void:
	if connected or not (e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT):
		return
	_go_off()
	if _blank:
		return
	var t := now()
	var tr := []
	for p in _mouse_trace:
		tr.append([p[0] - t, p[1], p[2]])
	shot.emit({"valid": true, "time": t, "trace": tr, "pos": e.position / get_viewport().get_visible_rect().size})
