extends Node
## Détonations enregistrées (assets/sons) : le coup et la culasse, l'écho du lieu, puis la douille qui retombe.
## Sur haut-parleurs, le suivi est prévenu de la détonation et de la douille, pour que le micro ne les prenne pas pour un tir.

const PLACES := ["sous_sol", "ruelle", "parking", "gare", "boite"]
const CASE_DB := -7.0
var live := false              # exercice en cours : le tir s'entend
var place := "sous_sol"        # lieu de l'exercice, pour l'écho
var _mine: Array = []
var _theirs: Array = []
var _echo := {}
var _cases := {}
var _last := {"tir": -1, "adverse": -1, "echo": -1, "douille": -1}      # clés fixes : deux fils y écrivent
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
	var load_set := func(name: String, n: int, ext: String) -> Array:
		return range(1, n + 1).map(func(i): return load("res://assets/sons/%s_%d.%s" % [name, i, ext]))
	_mine = load_set.call("tir", 6, "wav")
	_theirs = load_set.call("tir_adverse", 6, "wav")
	for p in PLACES:
		_echo[p] = load_set.call("echo_" + p, 2, "ogg")
		_cases[p] = load_set.call("douille_" + p, 5, "ogg")
	_me.play()
	_others.play()
	Tracker.bang.connect(_drop_case)

func shot() -> void:
	if live:
		_bang(_me, "tir", _mine, 0.0)

func enemy_shot() -> void:
	Ambiance.stun()
	_bang(_others, "adverse", _theirs, -2.0)

## Prévient le suivi d'un bruit que vont jouer les haut-parleurs : « bang » ou « case » (voir Engine.listening).
func warn(kind: String) -> void:
	_tx.put_packet(('{"cmd": "%s"}' % kind).to_utf8_buffer())

func _bang(voice: AudioStreamPlayer, kind: String, takes: Array, db: float) -> void:
	if Session.volume <= 0.0:
		return
	if not Session.headphones:
		warn("bang")
	_play(voice, kind, takes, db, 0.015)
	_play(voice, "echo", _echo[place], db, 0.03)

## La douille touche le sol une demi-seconde après le coup, à droite du tireur.
func _drop_case() -> void:
	if not live or Session.volume <= 0.0:
		return
	get_tree().create_timer(randf_range(0.5, 0.72)).timeout.connect(func():
		if live:
			if not Session.headphones:
				warn("case")
			_play(_others, "douille", _cases[place], CASE_DB, 0.06))

func _play(voice: AudioStreamPlayer, kind: String, takes: Array, db: float, detune: float) -> void:
	# Jamais deux fois de suite la même prise.
	var i := randi() % takes.size()
	if i == _last[kind]:
		i = (i + 1) % takes.size()
	_last[kind] = i
	(voice.get_stream_playback() as AudioStreamPlaybackPolyphonic).play_stream(takes[i], 0.0,
		linear_to_db(Session.volume / 100.0) + db, randf_range(1.0 - detune, 1.0 + detune))
