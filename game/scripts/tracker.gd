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
var devices := {"cameras": [], "mics": []}      # branchés, d'après la dernière réponse à look()
var view := {}                     # débogage : ce que le suivi tire de l'image ; vide si aucun écran n'appelle watch()
var view_image: ImageTexture       # et l'image de la caméra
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
var _eye: PacketPeerUDP            # images de la caméra, ouvert à la première demande
var _parts := {}                   # morceaux de l'image en cours d'arrivée
var _part_of := -1
var _asked := -10.0
var _watched := -10.0
var _viewed := -10.0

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
		devices = {"cameras": [], "mics": []}
	if view_image and (_ticks() - _watched > .5 or _ticks() - _viewed > 1.5):
		view = {}
		view_image = null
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
		"devices":
			devices = m
	message.emit(m)

# --- débogage et périphériques --------------------------------------------------------

static func _ticks() -> float:
	return Time.get_ticks_usec() / 1e6

## À appeler à chaque image tant qu'on veut voir la caméra : view et view_image suivent.
func watch() -> void:
	if _eye == null:
		_eye = PacketPeerUDP.new()
		if _eye.bind(5007, "127.0.0.1", 1 << 20) != OK:
			push_warning("Port 5007 occupé : pas d'image de la caméra")
	_watched = _ticks()
	if _watched - _asked > .5:
		_asked = _watched
		send({"cmd": "watch"})
	var whole := PackedByteArray()
	while _eye.is_bound() and _eye.get_available_packet_count() > 0:
		var p := _eye.get_packet()
		if p.size() < 5:
			continue
		if p.decode_u16(0) != _part_of:
			_part_of = p.decode_u16(0)
			_parts = {}
		_parts[p[2]] = p.slice(4)
		if _parts.size() == p[3]:
			whole = PackedByteArray()
			for i in p[3]:
				whole.append_array(_parts[i])
			_parts = {}
	if whole.size() > 4:      # la dernière complète seulement
		_show(whole)

func _show(whole: PackedByteArray) -> void:
	var n := whole.decode_u32(0)
	var info = JSON.parse_string(whole.slice(4, 4 + n).get_string_from_utf8())
	var img := Image.new()
	if not info is Dictionary or img.load_jpg_from_buffer(whole.slice(4 + n)) != OK:
		return
	view = info
	_viewed = _ticks()
	if view_image and Vector2i(view_image.get_size()) == img.get_size():
		view_image.update(img)
	else:
		view_image = ImageTexture.create_from_image(img)

## Demande la liste des caméras et des micros branchés ; elle arrive dans devices.
func look() -> void:
	send({"cmd": "devices"})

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
