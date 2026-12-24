class_name Afficheur
extends RefCounted
## Écran à cristaux liquides d'un chronomètre de tir : chiffres à sept segments.

const GLASS := Color("a9b8a0")
const DARK := Color("141a14")
const LIT := ["abcdef", "bc", "abdeg", "abcdg", "bcfg", "acdfg", "acdefg", "abc", "abcdefg", "abcdfg"]      # segments de chaque chiffre
## Extrémités des segments, en largeurs et demi-hauteurs de chiffre.
const ENDS := {"a": [Vector2(0, 0), Vector2(1, 0)], "b": [Vector2(1, 0), Vector2(1, 1)], "c": [Vector2(1, 1), Vector2(1, 2)], "d": [Vector2(0, 2), Vector2(1, 2)],
	"e": [Vector2(0, 1), Vector2(0, 2)], "f": [Vector2(0, 0), Vector2(0, 1)], "g": [Vector2(0, 1), Vector2(1, 1)]}

## t : temps du dernier tir en s, ou nul ; shots : nombre de tirs.
static func show_time(on: ScreenBase, r: Rect2, t: Variant, shots: int) -> void:
	on.draw_rect(r, Color("0c0e0c"))
	r = r.grow(-10)
	on.draw_rect(r, GLASS)
	on.text("TIR %d" % shots, r.position + Vector2(20, 40), 26, DARK)
	on.text("TEMPS", r.position + Vector2(20, r.size.y - 22), 26, DARK)
	var h := r.size.y - 52.0
	var said := "%5.2f" % minf(t if t != null else 0.0, 99.99)
	var x := r.end.x - 26.0
	for i in range(said.length() - 1, -1, -1):
		if said[i] == ".":
			x -= .20 * h
			on.draw_rect(Rect2(x, r.position.y + 26 + h - .11 * h, .11 * h, .11 * h), DARK)
			continue
		x -= .56 * h
		_digit(on, Vector2(x, r.position.y + 26), h, "" if said[i] == " " else LIT[int(said[i])])
		x -= .13 * h

static func _digit(on: ScreenBase, at: Vector2, h: float, lit: String) -> void:
	var thick := .11 * h
	var room := Vector2(.52 * h - thick, (h - thick) / 2.0)
	for s in ENDS:
		var a: Vector2 = at + Vector2(thick, thick) / 2.0 + ENDS[s][0] * room
		var b: Vector2 = at + Vector2(thick, thick) / 2.0 + ENDS[s][1] * room
		var along := (b - a).normalized() * thick / 2.0
		var side := along.orthogonal()
		a += along * .25
		b -= along * .25
		on.draw_colored_polygon(PackedVector2Array([a, a + along + side, b - along + side, b, b - along - side, a + along - side]), Color(DARK, 1.0 if s in lit else .06))
