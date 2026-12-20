class_name NpcBubble
extends Label3D
## A plain speech bubble: the line types on, stays long enough to read, and fades.

@export var letters_per_second := 45.0
@export var calm_color := Color(0.96, 0.96, 0.93)
@export var angry_color := Color(1.0, 0.72, 0.42)

var _line := ""
var _t := 0.0
var _hold := 0.0

func _init() -> void:
	billboard = BaseMaterial3D.BILLBOARD_ENABLED
	no_depth_test = true
	fixed_size = true
	pixel_size = 0.0011
	font_size = 24
	outline_size = 8
	width = 420.0
	autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	visible = false

## Show a line. `hold`: seconds it stays once it has typed on (0: by its length).
func say(line: String, hold := 0.0, angry := false) -> void:
	_line = line
	_t = 0.0
	_hold = hold if hold > 0.0 else maxf(1.6, line.length() * 0.06)
	modulate = angry_color if angry else calm_color
	visible = true

func is_talking() -> bool:
	return visible

func _process(delta: float) -> void:
	if not visible:
		return
	_t += delta
	text = _line.left(int(_t * letters_per_second))
	var left := _line.length() / letters_per_second + _hold + 0.25 - _t
	modulate.a = clampf(left / 0.25, 0.0, 1.0)
	outline_modulate.a = modulate.a
	visible = left > 0.0
