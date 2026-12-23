extends Node
## Détonations enregistrées (assets/sons). Le suivi est prévenu, pour que le micro ne les prenne pas pour un tir.

var live := false              # exercice en cours : le tir s'entend
var _mine: Array[AudioStream] = []
var _theirs: Array[AudioStream] = []
var _last := {}
var _me := _voice()            # réservé au tireur : joué depuis le fil réseau de Tracker
var _others := _voice()
var _tx := PacketPeerUDP.new()

func _voice() -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = AudioStreamPolyphonic.new()
	add_child(p)
	return p

func _ready() -> void:
	_tx.set_dest_address("127.0.0.1", 5006)
	for i in range(1, 7):
		_mine.append(load("res://assets/sons/tir_%d.wav" % i))
		_theirs.append(load("res://assets/sons/tir_adverse_%d.wav" % i))
	_me.play()
	_others.play()

func shot() -> void:
	if live:
		_play(_me, "tir", _mine, 0.0)

func enemy_shot() -> void:
	_play(_others, "adverse", _theirs, -2.0)

func _play(voice: AudioStreamPlayer, kind: String, set_: Array[AudioStream], db: float) -> void:
	if Session.volume <= 0.0:
		return
	# Jamais deux fois de suite la même prise.
	var i := randi() % set_.size()
	if i == _last.get(kind, -1):
		i = (i + 1) % set_.size()
	_last[kind] = i
	if not Session.headphones:
		_tx.put_packet('{"cmd": "bang"}'.to_utf8_buffer())
	(voice.get_stream_playback() as AudioStreamPlaybackPolyphonic).play_stream(set_[i], 0.0,
		linear_to_db(Session.volume / 100.0) + db, randf_range(0.985, 1.015))
