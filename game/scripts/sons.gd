extends Node
## Détonations enregistrées (assets/sons). Le suivi est prévenu, pour que le micro ne les prenne pas pour un tir.

var _mine: Array[AudioStream] = []
var _theirs: Array[AudioStream] = []
var _last := {}

func _ready() -> void:
	for i in range(1, 7):
		_mine.append(load("res://assets/sons/tir_%d.wav" % i))
		_theirs.append(load("res://assets/sons/tir_adverse_%d.wav" % i))

func shot() -> void:
	_play("tir", _mine, 0.0)

func enemy_shot() -> void:
	_play("adverse", _theirs, -2.0)

func _play(kind: String, set_: Array[AudioStream], db: float) -> void:
	if Session.volume <= 0.0:
		return
	# Jamais deux fois de suite la même prise.
	var i := randi() % set_.size()
	if i == _last.get(kind, -1):
		i = (i + 1) % set_.size()
	_last[kind] = i
	if not Session.headphones:
		Tracker.send({"cmd": "bang"})
	var p := AudioStreamPlayer.new()
	p.stream = set_[i]
	p.volume_db = linear_to_db(Session.volume / 100.0) + db
	p.pitch_scale = randf_range(0.985, 1.015)
	p.finished.connect(p.queue_free)
	add_child(p)
	p.play()
