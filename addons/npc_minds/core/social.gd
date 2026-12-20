class_name NpcSocial
extends Node
## The social world (autoload "Social"). The whole system meets here:
##
##   Social.report(&"insult", thief, baker)      somebody did something: every mind near enough
##                                               sees or hears it and judges it for itself
##   Social.add_person(player)                   people the NPCs can have feelings about
##   Social.now(), Social.skip_time(3600.0)      the clock memories fade by
##   Social.save_state(), Social.load_state(d)   everybody's memories, as plain data
##
## It holds no opinions: what people feel lives in their own minds (NpcMind).

## The one running, for the add-on's own scripts. They can't say `Social`: that name doesn't exist yet at
## the moment the plugin is switched on. In your game, use `Social`.
static var hub: NpcSocial

## A deed happened and every mind has taken it in.
signal deed_done(deed: NpcDeed)
## `teller` just passed news to `listener`.
signal gossip(teller: Node3D, listener: Node3D, memory: NpcMemory)
## A line for the event feed (debug views). See note().
signal noted(event: Dictionary)

const DEFAULT_CONTENT := "res://addons/npc_minds/content/default.json"
## Project setting: your own content files, loaded over the default one.
const CONTENT_SETTING := "npc_minds/content"
const PERSON_GROUP := &"person"
const KEEP_DEEDS := 200
const KEEP_EVENTS := 600

## Recent deeds, newest last.
var deeds: Array[NpcDeed] = []
## Recent events, newest last (debug views).
var events: Array[Dictionary] = []
## Print deeds and gossip to the console.
var verbose := false

var _clock := 0.0
var _next_deed := 1
var _event_seq := 0
var _people: Array[Node3D] = []      # everyone, worked out once a frame
var _people_frame := -1
var _bodies: Array[RID] = []

func _enter_tree() -> void:
	hub = self
	load_content(DEFAULT_CONTENT)
	for path in ProjectSettings.get_setting(CONTENT_SETTING, PackedStringArray()):
		load_content(path)

func _process(delta: float) -> void:
	_clock += delta

# ------------------------------------------------------------------ content

## Load deeds and lines from a JSON file. What it defines replaces what was there under the same
## name; everything else stays. Returns false if it can't be read.
func load_content(path: String) -> bool:
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK or not json.data is Dictionary:
		push_error("NPC Minds: can't read %s: line %d, %s" % [path, json.get_error_line(), json.get_error_message()])
		return false
	var data: Dictionary = json.data
	NpcDeed.book.merge(data.get("deeds", {}), true)
	NpcLines.merge(data.get("lines", {}))
	return true

# ------------------------------------------------------------------ time

## Seconds of game time. Memories fade by this clock; it stops while the game is paused.
func now() -> float:
	return _clock

## Let time pass at once: sleeping, waiting, travelling.
func skip_time(seconds: float) -> void:
	_clock += maxf(0.0, seconds)

# ------------------------------------------------------------------ people

## Let NPCs notice this node and have feelings about it. NPCs add themselves; call it for the
## player and for anyone else who does things.
func add_person(node: Node3D) -> void:
	node.add_to_group(PERSON_GROUP)
	_people_frame = -1

## Everyone in the world right now.
func people() -> Array[Node3D]:
	if _people_frame != Engine.get_physics_frames() or not _people.all(is_instance_valid):
		_people_frame = Engine.get_physics_frames()
		_people = []
		_bodies = []
		for n in get_tree().get_nodes_in_group(PERSON_GROUP):
			if n is Node3D and not n.is_queued_for_deletion():
				_people.append(n)
				if n is CollisionObject3D:
					_bodies.append((n as CollisionObject3D).get_rid())
	return _people

## Their collision bodies (nobody blocks anybody's view).
func bodies() -> Array[RID]:
	people()
	return _bodies

## A lasting id for a person: their `person_id` if they have one, else their node name. Give
## people a person_id if two of them share a node name, or if node names may change between saves.
func id_of(node: Node) -> String:
	if not is_instance_valid(node):
		return ""
	var given = node.get("person_id")
	return String(given) if given != null and String(given) != "" else String(node.name)

## The person with this id, or null if they aren't in the world.
func find(id: String) -> Node3D:
	for p in people():
		if id_of(p) == id:
			return p
	return null

## What people call them in a sentence: "Tariq", or "the Potter" for someone known by their trade
## (called_by_role). `spoken_name` wins if they have one ("the stranger").
func name_of(node: Node) -> String:
	if not is_instance_valid(node):
		return "someone"
	var spoken = node.get("spoken_name")
	if spoken != null and String(spoken) != "":
		return String(spoken)
	return "the " + shown_name(node) if node.get("called_by_role") == true else shown_name(node)

## Their name as shown on screen ("Potter").
func shown_name(node: Node) -> String:
	if not is_instance_valid(node):
		return ""
	var n = node.get("display_name")
	return String(n) if n != null and String(n) != "" else String(node.name)

## The mind of this body, or null (the player has none).
func mind_of(node: Node) -> NpcMind:
	return node.get("mind") as NpcMind if is_instance_valid(node) else null

# ------------------------------------------------------------------ deeds

## Somebody did something. `kind` is a name from the content files; `target` is who it was done to
## (or null); `at` is where (default: at the target, else at the actor). `extra` overrides any of
## the kind's numbers, and "what" names the object involved:
##   Social.report(&"gift", player, baker, Vector3.INF, {"what": "a loaf of bread", "kindness": 0.4})
## Returns the deed, after every mind near enough has taken it in.
func report(kind: StringName, actor: Node3D, target: Node3D = null, at := Vector3.INF, extra := {}) -> NpcDeed:
	if not is_instance_valid(actor):
		push_error("NPC Minds: report(%s) needs someone who did it" % kind)
		return null
	if not NpcDeed.book.has(String(kind)):
		push_warning("NPC Minds: unknown deed \"%s\": add it to your content file" % kind)
	var d := NpcDeed.new()
	d.id = _next_deed
	_next_deed += 1
	d.kind = kind
	d.actor = actor
	d.target = target
	d.actor_id = id_of(actor)
	d.actor_name = name_of(actor)
	d.target_id = id_of(target)
	d.target_name = name_of(target) if target else ""
	d.position = at if at != Vector3.INF else (target.global_position if target else actor.global_position)
	d.time = _clock
	d.data = (NpcDeed.book.get(String(kind), {}) as Dictionary).merged(extra, true)
	d.what = String(d.data.get("what", ""))
	for k in NpcDeed.TRAITS:
		d.set(k, float(d.data.get(k, d.get(k))))
	for mind in get_tree().get_nodes_in_group(NpcMind.GROUP):
		if (mind as NpcMind).perceive(d):
			d.witnesses += 1
	deeds.append(d)
	if deeds.size() > KEEP_DEEDS:
		deeds.pop_front()
	note(actor, &"deed", "%s  (%d noticed)" % [d.label(), d.witnesses], target)
	deed_done.emit(d)
	return d

# ------------------------------------------------------------------ saving

## Everything the minds know, as plain data (store it with FileAccess.store_var or var_to_str).
func save_state() -> Dictionary:
	var minds := {}
	for mind: NpcMind in get_tree().get_nodes_in_group(NpcMind.GROUP):
		minds[id_of(mind.body)] = mind.save_state()
	return {"clock": _clock, "next_deed": _next_deed, "minds": minds}

## Give everybody their memories back. People are matched by id_of().
func load_state(state: Dictionary) -> void:
	_clock = float(state.get("clock", 0.0))
	_next_deed = int(state.get("next_deed", 1))
	deeds.clear()
	var minds: Dictionary = state.get("minds", {})
	for mind: NpcMind in get_tree().get_nodes_in_group(NpcMind.GROUP):
		mind.load_state(minds.get(id_of(mind.body), {}))

# ------------------------------------------------------------------ the event feed

## Write down something that happened, for debug views. Nothing in the system reads it back.
## Kinds used here: deed, notice, act, say, chat, gossip, talk. Add your own freely.
func note(who: Node, kind: StringName, text: String, other: Node = null) -> void:
	_event_seq += 1
	var e := {"seq": _event_seq, "t": _clock, "kind": kind, "text": text, "who": who, "other": other,
		"who_name": shown_name(who), "other_name": shown_name(other)}
	events.append(e)
	if events.size() > KEEP_EVENTS:
		events.pop_front()
	if verbose and kind in [&"deed", &"gossip"]:
		print("%s: %s %s" % [kind, e.who_name, text])
	noted.emit(e)
