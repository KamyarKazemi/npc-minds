class_name NpcInspector
extends CanvasLayer
## Look inside a mind while the game runs. Add this node to any scene: it shows what the selected
## NPC feels about everybody, what it remembers and how it knows, how it scored its last decision,
## and a live feed of everything that happens in every mind.
##   Page Up / Page Down   previous / next NPC        (or click one in the world)
##   toggle_key            hide / show

@export var toggle_key: Key = KEY_F10
@export var width := 520.0

var selected: Node3D = null

var _panel := PanelContainer.new()
var _mind := RichTextLabel.new()
var _feed := RichTextLabel.new()
var _refresh_in := 0.0

const COLORS := {&"deed": "#ffd27a", &"notice": "#9ad0ff", &"act": "#c9a6ff", &"say": "#ffffff", &"chat": "#7fe0d0", &"gossip": "#ffe066"}

func _ready() -> void:
	layer = 80
	process_mode = Node.PROCESS_MODE_ALWAYS
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.065, 0.08, 0.9)
	style.set_content_margin_all(12)
	_panel.add_theme_stylebox_override("panel", style)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	_panel.offset_left = -width
	add_child(_panel)
	var rows := VBoxContainer.new()
	_panel.add_child(rows)
	for label: RichTextLabel in [_mind, _feed]:
		label.bbcode_enabled = true
		label.size_flags_vertical = Control.SIZE_EXPAND_FILL
		label.add_theme_font_size_override("normal_font_size", 13)
		label.add_theme_font_size_override("bold_font_size", 14)
		label.mouse_filter = Control.MOUSE_FILTER_PASS
		rows.add_child(label)
	_mind.size_flags_stretch_ratio = 2.0
	_feed.scroll_following = true
	NpcSocial.hub.noted.connect(_on_noted)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match (event as InputEventKey).keycode:
			toggle_key: _panel.visible = not _panel.visible
			KEY_PAGEUP: _step(-1)
			KEY_PAGEDOWN: _step(1)
	elif event is InputEventMouseButton and event.pressed and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT and _panel.visible:
		var hit := _under((event as InputEventMouseButton).position)
		if hit:
			selected = hit

func _npcs() -> Array[Node3D]:
	return NpcSocial.hub.people().filter(func(p: Node3D) -> bool: return NpcSocial.hub.mind_of(p) != null)

func _step(by: int) -> void:
	var all := _npcs()
	if not all.is_empty():
		selected = all[posmod(all.find(selected) + by, all.size())]

func _under(at: Vector2) -> Node3D:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return null
	var best: Node3D = null
	var best_d := 60.0
	for p in _npcs():
		var chest := p.global_position + Vector3.UP
		if cam.is_position_behind(chest):
			continue
		var d := cam.unproject_position(chest).distance_to(at)
		if d < best_d:
			best_d = d
			best = p
	return best

func _process(delta: float) -> void:
	_refresh_in -= delta
	if not _panel.visible or _refresh_in > 0.0:
		return
	_refresh_in = 0.2
	if not is_instance_valid(selected):
		_step(1)
	_mind.text = describe(selected) if is_instance_valid(selected) else "No NPCs in the scene."

## Everything about one mind, as BBCode.
static func describe(npc: Node3D) -> String:
	var mind := NpcSocial.hub.mind_of(npc)
	var now := NpcSocial.hub.now()
	var t := "[b]%s[/b]   %s\n" % [NpcSocial.hub.shown_name(npc), npc.call("doing") if npc.has_method("doing") else NpcMind.ACT_NAMES[mind.act]]
	t += "[color=#888]%s[/color]\n" % "  ".join(NpcMind.TRAITS.map(func(k: String) -> String: return "%s %.2f" % [k, mind.get(k)]))
	t += "mood %+.2f   agitation %.2f\n" % [mind.valence, mind.arousal]
	t += "\n[b]Deciding[/b]%s\n" % ("  about " + NpcSocial.hub.name_of(mind.act_inputs.who) if is_instance_valid(mind.act_inputs.get("who")) else "")
	for i in mind.act_scores.size():
		var on := i == mind.act
		t += "%s%-9s %s %.2f%s\n" % ["[color=#ffd27a]" if on else "[color=#999]", NpcMind.ACT_NAMES[i], "█".repeat(int(clampf(mind.act_scores[i], 0, 1.5) * 16)), mind.act_scores[i], "[/color]"]
	t += "\n[b]Feels[/b]\n"
	for p in NpcSocial.hub.people():
		if p != npc and mind.has_opinion(p):
			var f := mind.feelings(p)
			t += "%s   [color=#888]affinity %+.2f  trust %+.2f  respect %+.2f  fear %.2f[/color]\n" % [mind.describe(p), f.affinity, f.trust, f.respect, f.fear]
	t += "\n[b]Remembers[/b]\n"
	for i in range(mind.memories.size() - 1, -1, -1):
		var m := mind.memories[i]
		var how := "told by %s, %s" % [", ".join(m.heard_from), NpcMind.belief_words(m.belief)] if m.how == NpcMemory.TOLD else {NpcMemory.DONE: "done to me", NpcMemory.SAW: "saw it", NpcMemory.HEARD: "heard it"}[m.how] as String
		t += "%s %s   [color=#888]%s, %d%% left[/color]\n" % [m.who, m.label(), how, int(m.strength(now) * 100.0)]
	return t

func _on_noted(e: Dictionary) -> void:
	_feed.append_text("[color=#777]%d:%02d[/color] [b]%s[/b] [color=%s]%s[/color]\n" % [int(e.t) / 60, int(e.t) % 60, e.who_name, COLORS.get(e.kind, "#aaa"), String(e.text).replace("[", "[lb]")])
	if _feed.get_paragraph_count() > 300:
		_feed.remove_paragraph(0)
