extends Node
## Ambiance du lieu : une boucle, des sons ponctuels au hasard, les sons d'événements et la musique (assets/sons).
## Tout passe par ses propres bus, créés ici : celui des tirs reste direct. Une détonation coupe l'ambiance, comme dans un micro qui règle
## son niveau tout seul : elle ne remonte que peu à peu. L'arme du joueur, elle, s'entend toujours.
## Sur haut-parleurs, le suivi est prévenu des bruits secs, et la musique reste étouffée : ses percussions sonnent comme des tirs.

const PATH := "res://assets/sons/"
const PLACES := ["sous_sol", "parking", "ruelle", "gare", "boite", "stand", "hall"]
const SPOTS := {
	"sous_sol": ["goutte_1", "goutte_2", "tuyau", "porte_loin"],
	"parking": ["portiere", "pneus", "demarrage", "porte_loin"],
	"ruelle": ["chien_1", "chien_2", "sirene", "scooter", "fenetre"],
	"gare": ["annonce", "valise", "train", "klaxon_train"],
	"boite": ["rires_1", "rires_2", "klaxon", "portiere", "bouteille"],
	"stand": ["tirs_voisins", "porte_loin"],
	"hall": ["sirene", "porte_loin"],
}
const EVENTS := ["porte_claque", "verre_brise", "alarme_voiture", "petard", "cri_femme", "cri_homme", "panique", "dispute",
	"course", "coupure", "rallumage", "recharge", "vide", "touche", "tirs_loin", "pompe"]
const ROOM := {"sous_sol": [.55, .5, .16], "parking": [.8, .4, .24], "ruelle": [.35, .6, .12], "gare": [.95, .35, .26],
	"boite": [.45, .6, .12], "stand": [.5, .7, .14], "hall": [.9, .4, .24]}       # écho des événements : taille, amortissement, niveau
## Bruits secs que le micro peut prendre pour un tir : « bang » le rend sourd un instant, « case » plus exigeant.
const SHARP := {"porte_claque": "case", "coupure": "case", "rallumage": "case", "petard": "case", "tirs_loin": "case", "course": "case", "goutte_1": "case",
	"goutte_2": "case", "fenetre": "case", "verre_brise": "bang", "vide": "bang", "recharge": "bang", "pompe": "bang"}
const RELOAD_CLICKS := [.62, 1.08]     # s, les autres claquements du rechargement
const SPEAKER_OPEN := .2           # sur haut-parleurs : musique coupée au-dessus de 500 Hz, sans aucun faux tir à l'essai
const SPOT_WAIT := Vector2(6, 25)  # s entre deux sons ponctuels
const VOICES := 8                  # sons ponctuels et événements simultanés
const NEAR := 2.0                  # m : plus près, un événement ne devient pas plus fort
const LOUD := {"boite": .9}        # part du volume réglé, selon le lieu
const QUIET := .5                  # partout ailleurs
const CUES := 3.0                  # dB de plus pour les événements hors de la boîte : ils préviennent le joueur
const SPEECH := 4.0                # dB : une voix doit se comprendre, même à dix mètres
const OWN := ["vide", "recharge", "touche"]      # ce que le joueur fait ou subit : jamais coupé
const MUTED := -50.0               # dB, dès la détonation
const MUTE_FOR := .3               # s, puis remontée
const RISE := 26.0                 # dB par seconde
const BPM := 127.0                 # musique de la boîte de nuit
const FIRST_BEAT := 0.0            # s
const SILENT := -60.0

var _takes := {}                   # nom -> prises
var _bus := {}
var _loop: Array[AudioStreamPlayer] = [AudioStreamPlayer.new(), AudioStreamPlayer.new()]      # l'une s'efface quand l'autre monte
var _on := 0
var _place := ""
var _voices: Array[AudioStreamPlayer] = []
var _pan: Array[AudioEffectPanner] = []
var _reverb := AudioEffectReverb.new()
var _muffle := AudioEffectLowPassFilter.new()
var _music := AudioStreamPlayer.new()
var _open := 0.0                   # portes : 0 fermées, 1 ouvertes
var _open_to := 0.0
var _music_to := SILENT
var _duck := 0.0                   # dB retirés par la dernière détonation
var _hold := 0.0                   # s avant de remonter
var _next_spot := 0.0
var _last_spot := ""
var _latency := 0.0

func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	for p in PLACES:
		var s: AudioStreamOggVorbis = load(PATH + "ambiance_%s.ogg" % p)
		s.loop = true
		_takes[p] = s
		for n in SPOTS[p]:
			_takes[n] = [load(PATH + "ponctuel_%s.ogg" % n)]
	for n in EVENTS:
		var files := [n, n + "_1", n + "_2"].map(func(f): return PATH + f + ".ogg")
		_takes[n] = files.filter(func(f): return ResourceLoader.exists(f)).map(func(f): return load(f))
	_add_bus("Ambiance", "Master")                  # réglage de l'utilisateur et sourdine après un tir
	_add_bus("Arme", "Master")
	_add_bus("Evenements", "Ambiance")
	for b in ["Arme", "Evenements"]:
		AudioServer.add_bus_effect(_bus[b], _reverb)
	_add_bus("Musique", "Ambiance")
	_muffle.db = AudioEffectFilter.FILTER_12DB
	AudioServer.add_bus_effect(_bus.Musique, _muffle)
	for p in _loop:
		_add_player(p, "Ambiance")
	for i in VOICES:
		var bus := "Voix%d" % i
		_add_bus(bus, "Evenements")
		_pan.append(AudioEffectPanner.new())
		AudioServer.add_bus_effect(_bus[bus], _pan[i])
		_voices.append(AudioStreamPlayer.new())
		_add_player(_voices[i], bus)
	var song: AudioStreamOggVorbis = load(PATH + "musique_boite.ogg")
	song.loop = true
	_music.stream = song
	_add_player(_music, "Musique")
	Tracker.bang.connect(stun)

func _add_bus(name: String, send: String) -> void:
	var i := AudioServer.bus_count
	AudioServer.add_bus(i)
	AudioServer.set_bus_name(i, name)
	AudioServer.set_bus_send(i, send)
	_bus[name] = i

func _add_player(p: AudioStreamPlayer, bus: String) -> void:
	p.bus = bus
	p.volume_db = SILENT
	add_child(p)

## Boucle et sons ponctuels du lieu, en fondu d'une seconde.
func start(place: String) -> void:
	if place not in PLACES:
		place = "sous_sol"
	_place = place
	_next_spot = randf_range(3.0, 10.0)
	var room: Array = ROOM[place]
	_reverb.room_size = room[0]
	_reverb.damping = room[1]
	_reverb.wet = room[2]
	_reverb.hipass = .2
	if Session.ambience <= 0.0:
		return
	_on = 1 - _on
	_loop[_on].stream = _takes[place]
	_loop[_on].volume_db = -30.0
	_loop[_on].play(randf() * 30.0)

## Tout s'arrête en fondu : boucle, sons ponctuels, événements et musique.
func stop() -> void:
	_place = ""
	_music_to = SILENT

## Son d'événement. at : position dans le monde, l'œil du tireur étant en (0, y, 0), tourné vers -Z ; sans position, au centre.
func play(name: String, at := Vector3.INF, db := 0.0) -> void:
	if Session.ambience <= 0.0 or not _takes.has(name):
		return
	var pan := 0.0
	if at.is_finite():
		var d := maxf(Vector2(at.x, at.z).length(), .01)
		pan = clampf(at.x / maxf(d, NEAR), -.85, .85)
		db -= 20.0 * log(maxf(d, NEAR) / NEAR) / log(10.0) * .6
	_warn(name)
	if name in OWN:
		_emit(_takes[name].pick_random(), pan, db, "Arme")
	else:
		_emit(_takes[name].pick_random(), pan, db if LOUD.has(_place) else db + CUES)

## Quelqu'un parle, à cet endroit : who et line donnent le fichier, dans voix_hall. Renvoie le lecteur, nul sans son.
func speak(who: String, line: String, at: Vector3) -> AudioStreamPlayer:
	if Session.ambience <= 0.0:
		return null
	var d := maxf(Vector2(at.x, at.z).length(), NEAR)
	return _emit(load(PATH + "voix_hall/%s/%s.ogg" % [who, line]), clampf(at.x / d, -.85, .85), SPEECH - 8.0 * log(d / NEAR) / log(10.0), "Arme")

func _warn(name: String) -> void:
	if Session.headphones or not SHARP.has(name):
		return
	Sons.warn(SHARP[name])
	if name == "verre_brise":      # le choc, puis les éclats qui retombent
		get_tree().create_timer(.18).timeout.connect(Sons.warn.bind("case"))
	elif name == "pompe":           # vers l'arrière, puis vers l'avant
		get_tree().create_timer(.17).timeout.connect(Sons.warn.bind("bang"))
	elif name == "recharge":
		for s in RELOAD_CLICKS:
			get_tree().create_timer(s).timeout.connect(Sons.warn.bind("bang"))

func _emit(stream: AudioStream, pan: float, db: float, bus := "Evenements") -> AudioStreamPlayer:
	var i := 0
	for k in VOICES:                                # la première voix libre, sinon la plus avancée
		if not _voices[k].playing:
			i = k
			break
		if _voices[k].get_playback_position() > _voices[i].get_playback_position():
			i = k
	AudioServer.set_bus_send(_bus["Voix%d" % i], bus)
	_pan[i].pan = pan
	_voices[i].stream = stream
	_voices[i].volume_db = db
	_voices[i].play()
	return _voices[i]

## Musique de la boîte de nuit. open : 0 derrière les murs, 1 portes ouvertes ; -1 l'arrête en fondu.
func music(open: float) -> void:
	if open < 0.0:
		_music_to = SILENT
		return
	_open_to = clampf(open, 0.0, 1.0 if Session.headphones else SPEAKER_OPEN)
	_music_to = 0.0
	if not _music.playing and Session.ambience > 0.0:
		_open = _open_to
		_music.play()

## Phase du temps qu'on entend, de 0 à 1 ; -1 sans musique.
func beat() -> float:
	if not _music.playing:
		return -1.0
	var t := _music.get_playback_position() + AudioServer.get_time_since_last_mix() - _latency
	return fposmod((t - FIRST_BEAT) * BPM / 60.0, 1.0)

## Une détonation : l'ambiance et la musique se coupent net, puis remontent.
func stun() -> void:
	_duck = MUTED
	_hold = MUTE_FOR
	_level()

func _level() -> void:
	var own := linear_to_db(maxf(Session.ambience, .001) / 100.0)
	AudioServer.set_bus_volume_db(_bus.Arme, own)
	AudioServer.set_bus_volume_db(_bus.Ambiance, own + linear_to_db(LOUD.get(_place, QUIET)) + _duck)

func _process(delta: float) -> void:
	_hold = maxf(_hold - delta, 0.0)
	if _hold <= 0.0:
		_duck = move_toward(_duck, 0.0, RISE * delta)
	_level()
	for i in 2:
		_fade(_loop[i], 0.0 if i == _on and _place != "" else SILENT, delta)
	if _place == "":
		for v in _voices:
			if v.playing:
				_fade(v, SILENT, delta)
	elif Session.ambience > 0.0:
		_next_spot -= delta
		if _next_spot <= 0.0:
			_next_spot = randf_range(SPOT_WAIT.x, SPOT_WAIT.y)
			var others: Array = SPOTS[_place].filter(func(n): return n != _last_spot)
			_last_spot = others.pick_random()
			_warn(_last_spot)
			_emit(_takes[_last_spot][0], randf_range(-.8, .8), randf_range(-8.0, 0.0))
	_fade(_music, _music_to, delta)
	_open = lerpf(_open, _open_to, 1.0 - exp(-delta / .35))
	_muffle.cutoff_hz = 200.0 * pow(100.0, _open)
	AudioServer.set_bus_effect_enabled(_bus.Musique, 0, _open < .98)
	_latency = AudioServer.get_output_latency()

## Rapproche un lecteur du niveau voulu, à 40 dB par seconde, et l'arrête une fois inaudible.
func _fade(p: AudioStreamPlayer, to: float, delta: float) -> void:
	if not p.playing:
		return
	p.volume_db = move_toward(p.volume_db, to, 40.0 * delta)
	if p.volume_db <= SILENT + 10.0 and to <= SILENT:
		p.stop()
