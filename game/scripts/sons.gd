extends Node
## Détonations enregistrées (assets/sons) : le coup et la culasse, l'écho du lieu, puis la douille qui retombe.
## Sur haut-parleurs, le suivi est prévenu de la détonation et de la douille, pour que le micro ne les prenne pas pour un tir.

const PLACES := ["sous_sol", "ruelle", "parking", "gare", "boite", "stand"]
const CASE_DB := -7.0
const BEEP_DB := -8.0          # le bip et l'instructeur ne couvrent pas le coup de feu
const VOICE_DB := -3.0
const AUDIBLE := 40.0          # %, leur volume minimal : l'exercice en dépend
## Ce que dit l'instructeur du stand de tir : les consignes de Chrono.ORDERS, puis les ordres.
const LINES := ["tetes_torses", "cinq_torses", "deux_tirs", "torses_tete", "rechargement", "chargez", "pret", "attention", "etui",
	"faux_depart", "cessez"]
## Les instructeurs, dans assets/sons/voix, et leur nom dans les réglages ; "" : personne ne parle.
const SPEAKERS := {"homme_b": "Homme B, chaleureux", "homme_c": "Homme C, posé", "femme_b": "Femme B, énergique", "femme_c": "Femme C, ferme",
	"": "Aucune"}
const TAIL := .7               # s, écho du stand à la fin de chaque phrase
var live := false              # exercice en cours : le tir s'entend
var place := "sous_sol":       # lieu de l'exercice, pour l'écho ; le hall sonne comme la gare
	set(p): place = "gare" if p == "hall" else p
var _mine: Array = []
var _theirs: Array = []
var _long := {}                # arme longue d'un agresseur -> ses détonations
var _echo := {}
var _cases := {}
var _lines := {}               # phrases de l'instructeur choisi
var _speaker := ""
var _beep: AudioStream = load("res://assets/sons/bip.ogg")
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
	AudioServer.add_bus_effect(0, AudioEffectHardLimiter.new())      # un tir, son écho et l'ambiance ensemble ne saturent pas
	_tx.set_dest_address("127.0.0.1", 5006)
	var load_set := func(name: String, n: int, ext: String) -> Array:
		return range(1, n + 1).map(func(i): return load("res://assets/sons/%s_%d.%s" % [name, i, ext]))
	_mine = load_set.call("tir", 6, "wav")
	_theirs = load_set.call("tir_adverse", 6, "wav")
	_long = {"pompe": load_set.call("tir_pompe", 3, "wav"), "assaut": load_set.call("tir_assaut", 4, "wav")}
	for p in PLACES:
		_echo[p] = load_set.call("echo_" + p, 2, "ogg")
		_cases[p] = load_set.call("douille_" + p, 5, "ogg")
	_me.play()
	_others.play()
	Tracker.bang.connect(_drop_case)

func shot() -> void:
	if live:
		_bang(_me, "tir", _mine, 0.0)

## Un coup de feu, pour entendre la sortie choisie.
func sample() -> void:
	_bang(_others, "tir", _mine, 0.0)

func enemy_shot(gun := "pistolet") -> void:
	Ambiance.stun()
	_bang(_others, "adverse", _long.get(gun, _theirs), -2.0)

## Le bip du chronomètre. Renvoie l'instant où il s'entend, à l'horloge du jeu.
func beep() -> float:
	if not Session.headphones:
		warn("bang")
		get_tree().create_timer(.15).timeout.connect(warn.bind("bang"))      # il dure 0,3 s
	_clearly(_beep, BEEP_DB)
	return Tracker.now() + AudioServer.get_time_to_next_mix() + AudioServer.get_output_latency()

## L'instructeur parle. Renvoie la durée de la phrase ; nulle si sa voix est coupée.
func say(line: String) -> float:
	if Session.voice == "":
		return 0.0
	if _speaker != Session.voice:
		_speaker = Session.voice
		for l in LINES:
			_lines[l] = load("res://assets/sons/voix/%s/%s.ogg" % [_speaker, l])
	_clearly(_lines[line], VOICE_DB)
	if not Session.headphones:
		warn("bang", _lines[line].get_length())      # aucun tir n'est attendu, et « têtes » ou « torses » passeraient parfois pour un
	return _lines[line].get_length() - TAIL

func _clearly(what: AudioStream, db: float) -> void:
	(_others.get_stream_playback() as AudioStreamPlaybackPolyphonic).play_stream(what, 0.0, linear_to_db(maxf(Session.volume, AUDIBLE) / 100.0) + db)

## Prévient le suivi d'un bruit que vont jouer les haut-parleurs : « bang », le micro est alors sourd, ou « case » (voir Engine.listening).
## lasts : durée d'un « bang » plus long qu'une détonation, en s.
func warn(kind: String, lasts := 0.0) -> void:
	_tx.put_packet(('{"cmd": "%s", "for": %.2f}' % [kind, lasts]).to_utf8_buffer())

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
