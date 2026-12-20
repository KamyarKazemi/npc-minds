class_name NpcBody
extends CharacterBody3D
## A ready-made body for an NpcMind: it walks its rounds or keeps a post, stops to talk with others,
## answers what is said to it, and carries out what its mind decides (watch, avoid, run, confront,
## turn its back). Use npc.tscn as it is, or extend this script for your own NPCs.
##
## Needs a NavigationAgent3D child and a navigation mesh to walk on.
##
## To extend it, override the hooks at the bottom: _react(), _routine(), _on_pause(), _is_busy(),
## _make_bubble(); and add day_report() or dialogue_options() for NpcDialogue.

enum Role { WALKER, KEEPER }

## WALKER strolls between its waypoints. KEEPER stays where you put it: a stall, a gate, a desk.
@export var role: Role = Role.WALKER
@export var display_name := "Villager"
## Others call it "the Potter" rather than "Potter".
@export var called_by_role := false
## A lasting id for saving, if node names aren't unique or may change.
@export var person_id := ""
## A sentence or two about itself, for "Who are you?".
@export_multiline var backstory := ""
## Which set of lines it uses where there is one ("vendor" uses "key@vendor"; see the content files).
@export var line_set := ""
## Its personality (unless it has a child named Mind), its pauses and its choices of words come from
## this: different for everybody, the same every time.
@export var random_seed := 1
@export_group("Walking")
## The stops on its rounds, in world space.
@export var waypoints: PackedVector3Array = []
@export var walk_speed := 1.3
@export var run_speed := 3.2
## Seconds it lingers at each stop, between x and y.
@export var pause_range := Vector2(0.8, 2.5)
@export_group("Looks")
## Colour of the mesh named Body (transparent: leave it as it is).
@export var body_color := Color(0, 0, 0, 0)

const THINK_EVERY := 0.25
const CONFRONT_AGAIN := 45.0         ## it makes a scene with the same person at most this often, seconds
const MAX_SHOUT_ANSWERS := 3

var mind: NpcMind
## Where its post is (or where it started), and which way it faces there.
var home := Vector3.ZERO
var home_yaw := 0.0
## The conversation it is in or walking over to, or null.
var convo: NpcConversation = null
## Whom it is talking with through NpcDialogue or start_talk() (not other NPCs), or null.
var talking_to = null

@onready var _agent: NavigationAgent3D = $NavigationAgent3D

var _bubble: Node                    # say(line, hold, angry), is_talking(), text
var _rng := RandomNumberGenerator.new()
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _desired := Vector3.ZERO         # where its feet want to go this frame
var _think_in := 0.0
var _social_in := 0.0                # looking for company
var _chat_cooldown := 0.0
var _stop := 0                       # which waypoint
static var _ground_warned := false
var _linger := 0.0
var _clock := 0.0
var _spoke_at := -INF                # when it last said something (Social clock)
var _look_at := Vector3.ZERO         # something that caught its eye, and for how long
var _look_for := 0.0
var _glance_at := Vector3.ZERO       # a quick look, without stopping what it does
var _glance_for := 0.0
var _confronted := {}                # person id -> when it last made a scene with them
var _flinch_tween: Tween

func _ready() -> void:
	NpcSocial.hub.add_person(self)
	add_to_group("npc")
	get_tree().create_timer(3.0).timeout.connect(_check_ground)
	_rng.seed = random_seed
	_clock = _rng.randf() * 10.0
	_think_in = _rng.randf() * THINK_EVERY       # so a crowd doesn't all think on the same frame
	home = global_position
	home_yaw = rotation.y
	_agent.velocity_computed.connect(_move)
	if not waypoints.is_empty():
		_stop = _rng.randi() % waypoints.size()
	mind = get_node_or_null("Mind") as NpcMind
	if mind == null:
		mind = NpcMind.new()
		mind.name = "Mind"
		mind.randomize_personality(random_seed)
		add_child(mind)
	_bubble = _make_bubble()
	if _bubble.get_parent() == null:
		add_child(_bubble)
	if _bubble is NpcBubble and has_node("NameTag"):
		_bubble.visibility_changed.connect(func() -> void: $NameTag.visible = not _bubble.visible)
	if body_color.a > 0.0 and has_node("Body"):
		var mesh := $Body as MeshInstance3D
		var base := mesh.get_active_material(0) as StandardMaterial3D
		var mat: StandardMaterial3D = base.duplicate() if base else StandardMaterial3D.new()
		mat.albedo_color = body_color
		mesh.material_override = mat
	var tag := get_node_or_null("NameTag") as Label3D
	if tag:
		tag.text = display_name

func _exit_tree() -> void:
	if convo:
		convo.remove(self)

func keeps_post() -> bool:
	return role == Role.KEEPER

# ------------------------------------------------------------------ every frame

func _physics_process(delta: float) -> void:
	_clock += delta
	_think_in -= delta
	_social_in -= delta
	_chat_cooldown -= delta
	_look_for -= delta
	_glance_for -= delta
	if _think_in <= 0.0:
		think_now()
	if _social_in <= 0.0:
		_social_in = _rng.randf_range(1.5, 2.5)
		_look_for_company()
	_desired = Vector3.ZERO
	if convo and convo.host() == self:
		convo.step(delta)                            # the group it runs goes on whatever it does itself
	_act(delta)
	if not is_on_floor():
		velocity.y -= _gravity * delta
	if _agent.avoidance_enabled:
		_agent.velocity = Vector3(_desired.x, 0.0, _desired.z)
	else:
		_move(_desired)

func _move(safe: Vector3) -> void:
	velocity.x = safe.x
	velocity.z = safe.z
	move_and_slide()
	if Vector2(safe.x, safe.z).length() > 0.15:
		_face_dir(safe, 8.0)

## Do what the mind has decided.
func _act(delta: float) -> void:
	var who: Node3D = mind.toward if is_instance_valid(mind.toward) else null
	var busy_talking := is_instance_valid(talking_to)
	match mind.act if who else NpcMind.Act.ROUTINE:
		NpcMind.Act.FLEE:
			_move_away(who.global_position, run_speed, 9.0)
		NpcMind.Act.AVOID:
			if keeps_post():
				_go_to(in_front_of_post(-0.9), walk_speed * 0.8)   # backs off behind it
				_face(who.global_position, 5.0)
			else:
				_move_away(who.global_position, walk_speed, 6.0)
		NpcMind.Act.SHUN:
			if not keeps_post() and not busy_talking:
				_walk_rounds(delta)
				_desired *= 1.4                      # hurries along
			else:
				_face_dir(global_position - who.global_position, 4.0)
		NpcMind.Act.CONFRONT:
			if not keeps_post() and not busy_talking and global_position.distance_to(who.global_position) > 1.8:
				_go_to(who.global_position, walk_speed * 1.2)
			else:
				_face(who.global_position, 6.0)
			_return_to_post()
		NpcMind.Act.WELCOME, NpcMind.Act.WATCH:
			if convo and not busy_talking:
				_stand_with_group()
			else:
				_face(who.global_position, 6.0)
			_return_to_post()
		_:
			_go_about_its_day(delta, busy_talking)

func _go_about_its_day(delta: float, busy_talking: bool) -> void:
	if busy_talking:
		_face(talking_to.global_position, 7.0)
	elif convo:
		_stand_with_group()
	elif _routine(delta):
		pass                                         # your own script has something for it to do
	elif _look_for > 0.0:
		_face(_look_at, 6.0)
	elif keeps_post():
		_return_to_post()
		if _desired == Vector3.ZERO:
			rotation.y = lerp_angle(rotation.y, home_yaw + sin(_clock * 0.6) * 0.5, 1.0 - exp(-2.0 * delta))
	else:
		_walk_rounds(delta)

# ------------------------------------------------------------------ deciding

## Decide again now rather than at the next quarter second.
func think_now() -> void:
	_think_in = THINK_EVERY
	var before := mind.act
	var act := mind.think(NpcSocial.hub.people(), keeps_post())
	if act != before:
		_on_decided(before, act)

func _on_decided(before: NpcMind.Act, act: NpcMind.Act) -> void:
	var who: Node3D = mind.toward
	NpcSocial.hub.note(self, &"act", "%s -> %s%s" % [NpcMind.ACT_NAMES[before], NpcMind.ACT_NAMES[act], " " + NpcSocial.hub.name_of(who) if who else ""], who)
	if act in [NpcMind.Act.AVOID, NpcMind.Act.FLEE, NpcMind.Act.SHUN, NpcMind.Act.CONFRONT]:
		leave_conversation()
		if act != NpcMind.Act.CONFRONT and who:
			_head_away_from(who)
		if act != NpcMind.Act.CONFRONT:
			talking_to = null                        # wants nothing more to do with them
	match act:
		NpcMind.Act.WELCOME:
			if not is_instance_valid(talking_to):
				bark("welcome", who, false, 20.0)
		NpcMind.Act.WATCH:
			if _rng.randf() < 0.4:
				bark("watch", who)
		NpcMind.Act.AVOID:
			bark("avoid", who)
		NpcMind.Act.SHUN:
			bark("shun", who)
		NpcMind.Act.FLEE:
			bark("flee", who, true, 3.0)
		NpcMind.Act.CONFRONT:
			_make_a_scene(who)

## Standing up to somebody is a deed too: they take it to heart, and so do the people watching.
func _make_a_scene(who: Node3D) -> void:
	var id := NpcSocial.hub.id_of(who)
	if NpcSocial.hub.now() - float(_confronted.get(id, -INF)) < CONFRONT_AGAIN:
		return
	_confronted[id] = NpcSocial.hub.now()
	bark("confront", who, true, 0.0)
	if NpcSocial.hub.mind_of(who):
		NpcSocial.hub.report(&"confront", self, who)

# ------------------------------------------------------------------ talking

## Say something, in a bubble over its head.
func say(line: String, angry := false, hold := 0.0) -> void:
	if line == "":
		return
	_bubble.call("say", line, hold, angry)
	_spoke_at = NpcSocial.hub.now()
	NpcSocial.hub.note(self, &"say", line, talking_to if is_instance_valid(talking_to) else chat_partner())

## Say something nobody asked for: a "bark.<what>" line. Not more often than every `gap` seconds.
func bark(what: String, about: Node3D = null, angry := false, gap := 6.0) -> void:
	if NpcSocial.hub.now() - _spoke_at < gap or (gap > 0.0 and _bubble.call("is_talking")):
		return
	say(NpcLines.pick("bark." + what, _rng, {"who": NpcSocial.hub.name_of(about)}, "plain", line_set), angry)

## Somebody (the player) starts talking with it: it faces them until end_talk(), and if it was in a
## group the others wait. `interrupt` false: only its attention, the group talks on until
## convo.visitor_steps_in().
func start_talk(who: Node3D, interrupt := true) -> void:
	talking_to = who
	if interrupt and convo and convo.members.has(self) and convo.visitor == null and convo.members.size() > 1:
		convo.visitor_steps_in(who, self)
	think_now()

func end_talk() -> void:
	talking_to = null
	if convo and convo.addressed == self:
		convo.visitor_leaves()

## Who it is talking with in its group, or null.
func chat_partner() -> NpcBody:
	return convo.partner_of(self) if convo else null

## A quick look at something, without stopping what it is doing.
func glance_at(point: Vector3, seconds: float) -> void:
	_glance_at = point
	_glance_for = seconds

## Stop and look at something.
func look_at_point(point: Vector3, seconds: float) -> void:
	_look_at = point
	_look_for = seconds

## Do something in `seconds`, if it is still around by then.
func later(seconds: float, what: Callable) -> void:
	var t := create_tween()
	t.tween_interval(maxf(seconds, 0.001))
	t.tween_callback(what)

# ------------------------------------------------------------------ what happens around it

## The mind noticed a deed (NpcMind calls this).
func on_perceived(d: NpcDeed, m: NpcMemory) -> void:
	if not _react(d, m):
		if d.flag("attention"):
			_turn_to_noise(d)
		elif m.about_me():
			_take_it_personally(d, m)
		elif m.how == NpcMemory.SAW and d.threat > 0.3:
			look_at_point(d.position, 2.5)
			if _rng.randf() < mind.sociability * 0.8:
				later(_rng.randf_range(0.4, 1.0), bark.bind("witness", d.actor, true, 3.0))
	if convo and convo.members.has(d.actor) and mind.feelings(d.actor).affinity < -0.2:
		leave_conversation()                         # not going on chatting after that
	_think_in = 0.0                                  # decides on the next frame, once everybody has noticed

func _take_it_personally(d: NpcDeed, m: NpcMemory) -> void:
	if d.harm > 0.3:
		flinch_from(d.actor)
	if d.flag("in_dialogue"):
		return                                       # NpcDialogue does the talking
	var actor := d.actor
	if d.flag("answer"):
		later(0.55, _answer.bind(d.kind, actor))
	elif NpcLines.has("bark.done." + String(d.kind), line_set):
		_spoke_at = -INF
		later(0.3, bark.bind("done." + String(d.kind), actor, m.bad, 0.0))
	elif d.harm > 0.3:
		later(0.3, bark.bind("hurt", actor, true, 0.0))

func _answer(kind: StringName, from) -> void:
	if not is_instance_valid(from):
		return
	var style := mind.reply_style(kind, from)
	say(NpcLines.pick("reply." + String(kind), _rng, {"who": NpcSocial.hub.name_of(from)}, style, line_set), style in ["hostile", "curt"])

## A shout: everybody stops and looks, and a few answer.
func _turn_to_noise(d: NpcDeed) -> void:
	leave_conversation()
	look_at_point(d.actor.global_position, 4.0)
	var answered: int = d.data.get("answers", 0)
	if answered < MAX_SHOUT_ANSWERS and _rng.randf() < 0.35 + mind.sociability * 0.3:
		d.data["answers"] = answered + 1
		later(_rng.randf_range(0.5, 2.4), _answer.bind(d.kind, d.actor))

## Stagger back from somebody.
func flinch_from(who: Node3D) -> void:
	talking_to = null
	var away := global_position - who.global_position
	away.y = 0.0
	away = away.normalized() if away.length() > 0.01 else global_basis.z
	rotation.y = atan2(away.x, away.z)
	if _flinch_tween:
		_flinch_tween.kill()
	_flinch_tween = create_tween().set_trans(Tween.TRANS_SINE)
	_flinch_tween.tween_property(self, "rotation:x", 0.28, 0.09)
	_flinch_tween.parallel().tween_property(self, "global_position", away * 0.35, 0.22).as_relative()
	_flinch_tween.tween_property(self, "rotation:x", -0.06, 0.25)
	_flinch_tween.tween_property(self, "rotation:x", 0.0, 0.3)

# ------------------------------------------------------------------ company

func can_chat() -> bool:
	return convo == null and not is_instance_valid(talking_to) and mind.act == NpcMind.Act.ROUTINE \
		and _chat_cooldown <= 0.0 and _look_for <= 0.0 and not _is_busy()

## Every couple of seconds: is there somebody to talk to, or something to tell?
func _look_for_company() -> void:
	var stranger_around := false
	for p in NpcSocial.hub.people():
		if NpcSocial.hub.mind_of(p) == null and mind.sees(p) and (mind.known_for(p) < 600.0 or mind.hostility(p) > 0.2):
			stranger_around = true
	if not can_chat():
		return
	var urge := mind.news_urge()
	if urge > 0.15 and _rng.randf() < minf(urge, 0.9):
		seek_company(true)
	elif stranger_around and _rng.randf() < 0.5:
		seek_company(true)
	elif _rng.randf() < (0.04 if keeps_post() else mind.sociability * 0.25):
		seek_company()

## Find somebody free nearby and start talking, or walk over to a group with room. `eager`: it has
## something to say, so it looks further. Returns true if it found company.
func seek_company(eager := false) -> bool:
	if not can_chat():
		return false
	var reach := (7.0 if eager else 3.2) if keeps_post() else (11.0 if eager else 7.0)
	if not keeps_post() and _rng.randf() < 0.35 + mind.sociability * 0.5:
		for c in NpcConversation.all:
			if c.has_room() and _near(c.center, reach * 0.8) and c.members.all(_gets_along) and c.request_join(self):
				NpcSocial.hub.note(self, &"chat", "walks over to join a conversation")
				return true
	var best: NpcBody = null
	var best_d := reach
	for p in NpcSocial.hub.people():
		var n := p as NpcBody
		if n == null or n == self:
			continue
		var d := global_position.distance_to(n.global_position)
		if d * 0.6 >= best_d or not n.can_chat() or not _gets_along(n):
			continue
		if keeps_post() and n.keeps_post() and _rng.randf() < 0.8:
			continue
		if mind.tellable(n.mind):
			d *= 0.6                                 # somebody who hasn't heard yet is worth the walk
		if d < best_d:
			best_d = d
			best = n
	if best == null:
		_chat_cooldown = 3.0
		return false
	NpcConversation.start(self, best)
	return true

func _gets_along(other: NpcBody) -> bool:
	return mind.feelings(other).affinity > -0.2 and other.mind.feelings(self).affinity > -0.2

func leave_conversation() -> void:
	if convo:
		convo.remove(self)
		on_conversation_over()

## Its conversation ended, or it left it.
func on_conversation_over() -> void:
	convo = null
	_chat_cooldown = _rng.randf_range(14.0, 32.0)

func _stand_with_group() -> void:
	if not keeps_post():
		var place := convo.place_of(self)
		_go_to(place, walk_speed)
		if _desired == Vector3.ZERO and not _near(place, 4.0):
			leave_conversation()                     # can't get there: never mind
			return
	var look := convo.center
	if _glance_for > 0.0:
		look = _glance_at
	elif is_instance_valid(convo.visitor):
		look = convo.visitor.global_position
	elif is_instance_valid(convo.speaker) and convo.speaker != self:
		look = convo.speaker.global_position
	_face(look, 6.0)

# ------------------------------------------------------------------ getting around

func _walk_rounds(delta: float) -> void:
	if waypoints.is_empty():
		return
	if _linger > 0.0:
		_linger -= delta
		if _linger <= 0.0:
			_stop = (_stop + 1) % waypoints.size()
		return
	if _agent.target_position.distance_to(waypoints[_stop]) > 0.5:
		_agent.target_position = waypoints[_stop]
	if _agent.is_navigation_finished():
		_linger = _rng.randf_range(pause_range.x, pause_range.y)
		if not _on_pause() and _rng.randf() < mind.sociability * 0.9:
			seek_company()
		return
	_step_toward(_agent.get_next_path_position(), walk_speed)

## The usual reason nobody walks: there is no baked navigation under them. Says so once.
func _check_ground() -> void:
	if _ground_warned or waypoints.is_empty() or not is_inside_tree():
		return
	if not NavigationServer3D.map_get_closest_point_owner(_agent.get_navigation_map(), global_position).is_valid():
		_ground_warned = true
		push_warning("NPC Minds: %s can't walk, there is no baked NavigationRegion3D in this scene." % display_name)

## Carry on its rounds at the stop furthest from `who`.
func _head_away_from(who: Node3D) -> void:
	for i in waypoints.size():
		if waypoints[i].distance_squared_to(who.global_position) > waypoints[_stop].distance_squared_to(who.global_position):
			_stop = i
	_linger = 0.0

func _go_to(spot: Vector3, speed: float) -> void:
	if _near(spot, 0.25):
		return
	if _agent.target_position.distance_to(spot) > 0.3:
		_agent.target_position = spot
	_step_toward(_agent.get_next_path_position(), speed)

func _move_away(from: Vector3, speed: float, far_enough: float) -> void:
	if not _near(from, far_enough):
		_face(from, 5.0)                             # far enough: turn and keep an eye on them
		return
	var away := global_position - from
	away.y = 0.0
	var goal := global_position + (away.normalized() if away.length() > 0.01 else global_basis.z) * 3.0
	goal = NavigationServer3D.map_get_closest_point(_agent.get_navigation_map(), goal)
	if _agent.target_position.distance_to(goal) > 1.0:
		_agent.target_position = goal
	_step_toward(_agent.get_next_path_position(), speed)

func _step_toward(point: Vector3, speed: float) -> void:
	var dir := point - global_position
	dir.y = 0.0
	if dir.length() > 0.05:
		_desired = dir.normalized() * speed

func _return_to_post() -> void:
	if keeps_post() and not _near(home, 0.35):
		_go_to(home, walk_speed * 0.8)

## A spot `metres` in front of its post (negative: behind it).
func in_front_of_post(metres: float) -> Vector3:
	return home + Basis(Vector3.UP, home_yaw) * Vector3(0.0, 0.0, -metres)

func _near(point: Vector3, metres: float) -> bool:
	return Vector2(point.x - global_position.x, point.z - global_position.z).length() <= metres

func _face(point: Vector3, rate: float) -> void:
	_face_dir(point - global_position, rate)

func _face_dir(dir: Vector3, rate: float) -> void:
	if Vector2(dir.x, dir.z).length() > 0.05:
		rotation.y = lerp_angle(rotation.y, atan2(-dir.x, -dir.z), 1.0 - exp(-rate * get_physics_process_delta_time()))

# ------------------------------------------------------------------ hooks for your own NPCs

## It noticed a deed. Return true if you dealt with it and the usual reaction shouldn't happen.
func _react(_deed: NpcDeed, _memory: NpcMemory) -> bool:
	return false

## Something of its own to do instead of its rounds (work, shopping). Return true while it is at it.
func _routine(_delta: float) -> bool:
	return false

## It paused at a stop on its rounds. Return true if it found something to do.
func _on_pause() -> bool:
	return false

## Too busy to stop and talk?
func _is_busy() -> bool:
	return false

## What it speaks with: any node with say(line, hold, angry) and is_talking().
func _make_bubble() -> Node:
	var b := NpcBubble.new()
	b.name = "Speech"
	b.position.y = 2.1
	return b

## What it is doing, in words (debug views).
func doing() -> String:
	if is_instance_valid(talking_to):
		return "talking to %s" % NpcSocial.hub.name_of(talking_to)
	if mind.act != NpcMind.Act.ROUTINE and is_instance_valid(mind.toward):
		var who := NpcSocial.hub.name_of(mind.toward)
		return ["", "welcoming %s", "keeping an eye on %s", "keeping away from %s", "running from %s", "confronting %s", "ignoring %s"][mind.act] % who
	if convo:
		var others := convo.members.filter(func(m) -> bool: return m != self).map(func(m) -> String: return NpcSocial.hub.shown_name(m))
		if convo.joining.has(self):
			return "walking over to " + ", ".join(others)
		return "talking with %s%s" % [", ".join(others), " about " + convo.topic_words() if convo.topic != "" else ""]
	if _look_for > 0.0:
		return "looking at something"
	return "at their post" if keeps_post() else ("pausing" if _linger > 0.0 else "walking")
