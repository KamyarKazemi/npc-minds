class_name NpcConversation
extends RefCounted
## Two to four NPCs talking together, standing in a loose circle and taking turns.
##   * A subject is an exchange, not a line. Passing news on goes: the telling, each listener
##     reacting by how far THEY believe it, a question, the details, a last word. What is told is a
##     real memory, and everybody in the group really learns it.
##   * Nobody talks about a person who can hear them: if that person walks up, they break off and
##     change the subject.
##   * Somebody who wants in walks over, waits for a pause and asks. Two groups that end up side by
##     side become one, or shuffle apart.
##   * Somebody (the player, say) can step in to talk with one of them: the group waits.
##
## NpcBody starts and runs these by itself. To stage one: NpcConversation.start(a, b).

const MAX_PEOPLE := 4
const EARSHOT := 7.0

## Every conversation going on.
static var all: Array[NpcConversation] = []
static var _recent_small_talk: Array = []

var members: Array = []              ## NpcBody: the people in it
var joining: Array = []              ## on their way over
var center := Vector3.ZERO
var ended := false
## What they're talking about: "", "news", "gawk" or "smalltalk".
var topic := ""
## The person they're talking about (a person id), or "".
var about_id := ""
## Who is speaking now (the others turn to them), or null.
var speaker = null
## Somebody outside the group who is talking with `addressed`, one of its members.
var visitor = null
var addressed = null
## Everything said so far: "Name: line".
var transcript: Array[String] = []

var _rng := RandomNumberGenerator.new()
var _anchor = null                   # a member who keeps a post: the circle forms in front of it
var _turns: Array[Dictionary] = []   # what is still to be said: {role, line, voice?, then?}
var _roles := {}                     # "A".."D" -> who has that part in this subject
var _last_speaker = null
var _pause := 1.0                    # seconds to the next line
var _waited := 0.0                   # for everybody to be in their place
var _subjects_left := 1
var _merge_check := 1.5
var _angles := {}                    # person -> their place on the circle
var _asked := {}                     # joiners who have asked and are waiting for a welcome
var _quiet := {}                     # joiners who come in without asking (they came with somebody)
var _news: NpcMemory = null          # the news being told, and by whom (newcomers overhear it)
var _teller = null
var _took_it := {}                   # listener -> how they took it: a belief, KNEW or SAW_IT
const KNEW := -1.0
const SAW_IT := -2.0

# ------------------------------------------------------------------ starting and ending

static func start(a: NpcBody, b: NpcBody) -> NpcConversation:
	var c := NpcConversation.new()
	c._rng.seed = hash([a.random_seed, b.random_seed, NpcSocial.hub.now()])     # the same every run
	c.members = [a, b]
	c._subjects_left = 2 if c._rng.randf() < 0.3 else 1
	for m in c.members:
		if m.keeps_post():
			c._anchor = m
		m.convo = c
	c._place()
	c._hand_out_places()
	all.append(c)
	NpcSocial.hub.note(a, &"chat", "starts talking with %s" % NpcSocial.hub.shown_name(b), b)
	return c

## The member who runs it.
func host() -> NpcBody:
	for m in members:
		if is_instance_valid(m):
			return m
	return null

func has_room() -> bool:
	return not ended and members.size() + joining.size() < MAX_PEOPLE

## Walk over and ask to join. False if there is no room.
func request_join(who: NpcBody, quietly := false) -> bool:
	if not has_room() or members.has(who) or joining.has(who):
		return false
	joining.append(who)
	if quietly:
		_quiet[who] = true
	who.convo = self
	_hand_out_places()
	return true

## Somebody leaves.
func remove(who: NpcBody) -> void:
	members.erase(who)
	joining.erase(who)
	_quiet.erase(who)
	_asked.erase(who)
	if who.convo == self:
		who.convo = null
	if speaker == who:
		speaker = null
	if addressed == who:
		visitor = null
		addressed = null
	if members.size() < 2 and (members.is_empty() or joining.is_empty()):
		end()
	else:
		_hand_out_places()

func end() -> void:
	if ended:
		return
	ended = true
	all.erase(self)
	_turns.clear()
	for m in _everybody():
		if m.convo == self:
			m.on_conversation_over()
	members.clear()
	joining.clear()

## Whom `who` is talking with: the speaker, or anybody else in it.
func partner_of(who: NpcBody) -> NpcBody:
	if is_instance_valid(speaker) and speaker != who:
		return speaker
	for m in members:
		if m != who and is_instance_valid(m):
			return m
	return null

func _everybody() -> Array:
	return (members + joining).filter(func(p) -> bool: return is_instance_valid(p))

# ------------------------------------------------------------------ where everyone stands

func _place() -> void:
	if _anchor:
		center = _anchor.in_front_of_post(1.15)
		return
	center = Vector3.ZERO
	for m in members:
		center += m.global_position / members.size()

## Places on the circle, keeping everybody's order around it so nobody walks through the middle.
func _hand_out_places() -> void:
	var order := _everybody()
	if order.is_empty():
		return
	if not order.has(_anchor):
		_anchor = null
	var first: Node3D = _anchor if _anchor else order[0]
	var from := _angle_of(first.home if _anchor else first.global_position)
	order.sort_custom(func(p: Node3D, q: Node3D) -> bool:
		return _turn(p, first, from) < _turn(q, first, from))
	_angles.clear()
	for i in order.size():
		_angles[order[i]] = from + TAU * i / order.size()

func _turn(p: Node3D, first: Node3D, from: float) -> float:
	return -1.0 if p == first else wrapf(_angle_of(p.global_position) - from, 0.0, TAU)

func _angle_of(p: Vector3) -> float:
	return atan2(p.z - center.z, p.x - center.x)

func place_of(who: NpcBody) -> Vector3:
	if who == _anchor:
		return who.home
	var radius := 1.15 if _anchor else float([0.6, 0.6, 0.6, 0.95, 1.1][clampi(_angles.size(), 0, 4)])
	var a := float(_angles.get(who, 0.0))
	return center + Vector3(cos(a), 0.0, sin(a)) * radius

func _in_place(who: NpcBody) -> bool:
	return who == _anchor or _flat(place_of(who) - who.global_position) < 0.9

static func _flat(v: Vector3) -> float:
	return Vector2(v.x, v.z).length()

# ------------------------------------------------------------------ running it

## Called every physics frame by the host.
func step(delta: float) -> void:
	if ended:
		return
	members = members.filter(func(m) -> bool: return is_instance_valid(m) and m.convo == self)
	joining = joining.filter(func(m) -> bool: return is_instance_valid(m) and m.convo == self)
	if members.size() < 2 and joining.is_empty():
		end()
		return
	if visitor != null:
		# somebody is talking with one of us: wait for them (walking off without a word ends it)
		if not is_instance_valid(visitor) or _flat(visitor.global_position - center) > 9.0:
			visitor_leaves()
		return
	if about_id != "":
		var subject := NpcSocial.hub.find(about_id)
		if subject and _flat(subject.global_position - center) < EARSHOT:
			_change_subject_in_a_hurry(subject)
	_merge_check -= delta
	if _merge_check <= 0.0:
		_merge_check = 1.5
		_meet_neighbours()
	if _waited < 5.0 and not members.all(_in_place):
		_waited += delta
		return
	_pause -= delta
	if _pause > 0.0:
		return
	_waited = 0.0
	_let_somebody_in()
	if _turns.is_empty():
		if members.size() < 2:
			_pause = 0.5
			return
		if _subjects_left > 0:
			_subjects_left -= 1
			_pick_subject()
		else:
			_say_goodbye()
	if not _turns.is_empty():
		_take_turn(_turns.pop_front())

func _take_turn(turn: Dictionary) -> void:
	if turn.get("end", false):
		for a in members:
			for b in members:
				if a != b:
					a.mind.warm_to(b)
		end()
		return
	var who := _who_has(turn.role)
	if who == null:
		_pause = 0.05                                # nobody to say it: skip it
		return
	if turn.has("before"):
		(turn.before as Callable).call(who)
	var line := String((turn.line as Callable).call(who) if turn.line is Callable else turn.line)
	if line == "":
		_pause = 0.05
		return
	line = NpcLines.fill(String(turn.get("lead", "")) + line)
	who.say(line, false, 1.2 + line.length() * 0.035)
	transcript.append("%s: %s" % [NpcSocial.hub.shown_name(who), line])
	speaker = who
	_last_speaker = who
	_pause = clampf(1.0 + line.length() / 19.0, 2.0, 4.4) + _rng.randf() * 0.4
	if turn.has("after"):
		(turn.after as Callable).call(who)

## A part ("A".."D"), a person, or "any" (anyone but the last to speak).
func _who_has(role) -> NpcBody:
	if role is NpcBody:
		return role if is_instance_valid(role) and role.convo == self else null
	if role is Object:
		return null                                  # somebody who has since been freed
	if role == "any":
		var pool := members.filter(func(m) -> bool: return m != _last_speaker)
		return pool[_rng.randi() % pool.size()] if not pool.is_empty() else host()
	var who = _roles.get(role)
	return who if is_instance_valid(who) and members.has(who) else null

func _add(role, line, extra := {}) -> void:
	_turns.append({"role": role, "line": line}.merged(extra))

## A line by key, in the words of whoever says it.
func _line(key: String, tokens := {}, voice := "plain") -> Callable:
	return func(who: NpcBody) -> String: return NpcLines.pick(key, _rng, tokens, voice, who.line_set)

# ------------------------------------------------------------------ subjects

func _pick_subject() -> void:
	var first := topic == ""
	var starter: NpcBody = members[0] if first else members[_rng.randi() % members.size()]
	_turns.clear()
	_news = null
	about_id = ""
	var score := 0.35 + _rng.randf() * 0.2           # how good small talk looks right now
	var news: NpcMemory = null
	var teller: NpcBody = null
	for m in members:
		for o in members:
			if m == o:
				continue
			var n: NpcMemory = m.mind.tellable(o.mind)
			if n == null or _can_hear_us(n.who_id):
				continue
			var s: float = 0.5 + (absf(n.affinity) + n.fear) * 1.2 * (0.6 + m.mind.sociability)
			if s > score:
				score = s
				news = n
				teller = m
	if news:
		_tell_news(news, teller)
	else:
		var outsider := _somebody_to_stare_at(starter, score)
		if outsider:
			_stare_at(outsider, starter)
		else:
			_small_talk(starter)
	if not first and not _turns.is_empty():
		_turns[0]["lead"] = NpcLines.pick("talk.next_subject", _rng) + " "
	NpcSocial.hub.note(starter, &"chat", "talk turns to %s (%d people)" % [topic_words(), members.size()])

## What they're on about, in words (debug views).
func topic_words() -> String:
	match topic:
		"news": return "what %s did" % _news.who if _news else "something that happened"
		"gawk": return "a stranger"
		"smalltalk": return "nothing much"
	return ""

func _cast(a: NpcBody) -> void:
	_roles = {"A": a}
	var rest := members.filter(func(m) -> bool: return m != a)
	rest.shuffle()
	for i in mini(rest.size(), 3):
		_roles["BCD"[i]] = rest[i]

func _can_hear_us(id: String) -> bool:
	var p := NpcSocial.hub.find(id)
	return p != null and _flat(p.global_position - center) < EARSHOT * 1.3

## Small talk is the one thing here that is only words: short exchanges from the content file.
func _small_talk(a: NpcBody) -> void:
	topic = "smalltalk"
	_cast(a)
	var arcs: Array = NpcLines.book.get("talk.smalltalk", [])
	if arcs.is_empty():
		return
	# not one that was going round a moment ago
	var fresh := arcs.filter(func(x: Array) -> bool: return not _recent_small_talk.has(x[0]))
	var arc: Array = fresh[_rng.randi() % fresh.size()] if not fresh.is_empty() else arcs[_rng.randi() % arcs.size()]
	_recent_small_talk.append(arc[0])
	if _recent_small_talk.size() > arcs.size() / 2:
		_recent_small_talk.pop_front()
	for i in arc.size():
		_add("A" if i % 2 == 0 else "B", arc[i])
		if i in [1, 3]:
			_add("C" if i == 1 else "D", _line("talk.chime_in"))

## Somebody without a mind (the player) in plain sight is worth a remark while they're still new.
func _somebody_to_stare_at(starter: NpcBody, to_beat: float) -> Node3D:
	for p in NpcSocial.hub.people():
		if NpcSocial.hub.mind_of(p) != null or _can_hear_us(NpcSocial.hub.id_of(p)) or not starter.mind.sees(p):
			continue
		var novelty := 1.0 - smoothstep(0.0, 900.0, starter.mind.known_for(p))
		if 0.35 + novelty * 0.6 + starter.mind.sociability * 0.2 > to_beat:
			return p
	return null

func _stare_at(p: Node3D, a: NpcBody) -> void:
	topic = "gawk"
	about_id = NpcSocial.hub.id_of(p)
	_cast(a)
	var liking := float(a.mind.feelings(p).affinity)
	var key := "talk.gawk.bad" if liking < -0.15 else ("talk.gawk.good" if liking > 0.2 else "talk.gawk")
	var t := {"who": NpcSocial.hub.name_of(p)}
	_add("A", _line(key, t))
	_add("B", _line(key + ".answer", t))
	_add("C", _line("talk.gawk.ask", t))
	_add("A", _line("talk.gawk.guess", t))
	_add("any", _line("talk.gawk.close", t))

# ------------------------------------------------------------------ passing news on

func _tell_news(news: NpcMemory, teller: NpcBody) -> void:
	topic = "news"
	about_id = news.who_id
	_news = news
	_teller = teller
	_took_it.clear()
	_cast(teller)
	_add("A", _telling.bind(news), {"before": _everybody_hears.bind(news)})
	for r in ["B", "C", "D"]:
		_add(r, _reaction.bind(news))
	_add("B", _line("news.ask"))
	_add("A", _details.bind(news))
	_add("any", _last_word.bind(news))

## Everybody in the group hears it and makes up their own mind.
func _everybody_hears(teller: NpcBody, news: NpcMemory) -> void:
	for o in members:
		if o != teller:
			_hears(o, news, teller)

func _hears(o: NpcBody, news: NpcMemory, teller: NpcBody) -> void:
	var theirs := o.mind.memory_of(news.deed_id)
	var got := o.mind.hear_rumour(news, teller)
	if theirs:
		_took_it[o] = KNEW if theirs.how == NpcMemory.TOLD else SAW_IT
	else:
		_took_it[o] = got.belief if got else 0.5
	if got:
		NpcSocial.hub.gossip.emit(teller, o, got)

## How a teller puts it: by how they know, and whether they believe it themselves.
static func telling(m: NpcMemory, speaker: NpcBody, rng: RandomNumberGenerator) -> String:
	var rude: bool = NpcVoice.short_fuse(speaker.mind) or speaker.mind.feelings_by_id(m.who_id).affinity < -0.4
	var by_victim := m.told_by() != "" and m.told_by() == m.victim
	var t := NpcVoice.tell(m, speaker, null, rude and m.bad, rng, by_victim)
	t["teller"] = m.told_by()
	var key := "news.tell." + String(m.how)
	if m.how == NpcMemory.TOLD and m.belief < 0.4:
		key += ".doubt"
	elif m.how == NpcMemory.DONE and not m.bad:
		key += ".good"
	return NpcLines.pick(key, rng, t, "rude" if rude else "plain", speaker.line_set)

func _telling(who: NpcBody, news: NpcMemory) -> String:
	return telling(news, who, _rng)

func _reaction(who: NpcBody, news: NpcMemory) -> String:
	var b := float(_took_it.get(who, 0.5))
	var t := {"who": news.who, "victim": news.victim}
	var kind := "bad" if news.bad else "good"
	if b == SAW_IT:
		return NpcLines.pick("news.react.saw_it", _rng, t)
	if b == KNEW:
		return NpcLines.pick("news.react.knew", _rng, t)
	if news.about_me() and b >= 0.4:
		return NpcLines.pick("news.react.to_victim." + kind, _rng, t)
	if b >= 0.7:
		return NpcLines.pick("news.react.believe." + kind, _rng, t)
	if b < 0.4:
		return NpcLines.pick("news.react.doubt." + kind, _rng, t)
	return NpcLines.pick("news.react.unsure", _rng, t)

func _details(who: NpcBody, news: NpcMemory) -> String:
	var ago := NpcSocial.hub.now() - news.happened
	var when := NpcLines.pick("news.when." + ("now" if ago < 120.0 else ("recent" if ago < 900.0 else "earlier")), _rng)
	return NpcLines.pick("news.details." + String(news.how), _rng, {"when": when, "teller": news.told_by()}, "plain", who.line_set)

## The last word goes by how the group as a whole took it.
func _last_word(_who: NpcBody, news: NpcMemory) -> String:
	var sure := 0.0
	for o in _took_it:
		sure += 1.0 if float(_took_it[o]) < 0.0 else float(_took_it[o])
	sure /= maxf(1.0, _took_it.size())
	var key := "doubt" if sure < 0.4 else ("unsure" if sure < 0.6 else ("bad" if news.bad else "good"))
	return NpcLines.pick("news.close." + key, _rng, {"who": news.who})

## The person they're talking about just walked up.
func _change_subject_in_a_hurry(subject: Node3D) -> void:
	for j in _asked.keys():
		_welcome(j)                                  # their welcome would be lost with the subject
	about_id = ""
	_turns.clear()
	_small_talk(_last_speaker if members.has(_last_speaker) else members[_rng.randi() % members.size()])
	if not _turns.is_empty():
		_turns[0]["lead"] = NpcLines.pick("talk.caught", _rng) + " "
	for m in members:
		m.glance_at(subject.global_position, _rng.randf_range(0.7, 1.5))
	_pause = _rng.randf_range(0.9, 1.4)              # an awkward little silence
	NpcSocial.hub.note(host(), &"chat", "%s came within earshot: they change the subject" % NpcSocial.hub.name_of(subject), subject)

# ------------------------------------------------------------------ joining, merging, leaving

func _let_somebody_in() -> void:
	for j in joining:
		if not _in_place(j) or _asked.has(j):
			continue
		if _quiet.has(j):
			_welcome(j)
		else:
			_asked[j] = true
			_turns.push_front({"role": "any", "line": _line("talk.welcome"), "after": func(_w: NpcBody) -> void: _welcome(j)})
			_turns.push_front({"role": j, "line": _line("talk.join")})
		return

func _welcome(j) -> void:
	if not is_instance_valid(j) or not joining.has(j):
		return
	joining.erase(j)
	_asked.erase(j)
	_quiet.erase(j)
	members.append(j)
	for r in ["B", "C", "D"]:
		if not members.has(_roles.get(r)):
			_roles[r] = j
			break
	if topic == "news" and _news and is_instance_valid(_teller) and j != _teller:
		_hears(j, _news, _teller)                    # walked up in the middle of it
	NpcSocial.hub.note(j, &"chat", "joins the conversation (%d people)" % members.size())

## Two groups side by side become one if there is room; if not, the smaller one shuffles away.
func _meet_neighbours() -> void:
	for other in all:
		if other == self or other.ended or _flat(other.center - center) > 3.6:
			continue
		var mine := _everybody().size()
		var theirs := other._everybody().size()
		if theirs > mine or (theirs == mine and other.get_instance_id() < get_instance_id()):
			continue                                 # the bigger one does this
		if mine + theirs <= MAX_PEOPLE and other._anchor == null:
			var movers := other._everybody()
			other.members.clear()
			other.joining.clear()
			other.ended = true
			other._turns.clear()
			all.erase(other)
			for i in movers.size():
				request_join(movers[i], i > 0)       # the first one asks for all of them
		else:
			var away := other.center - center
			away.y = 0.0
			other.center += (away.normalized() if away.length() > 0.01 else Vector3.RIGHT) * 2.6
		return

func _say_goodbye() -> void:
	_add("any", _line("talk.leave"))
	_add("any", _line("talk.bye"))
	_turns.append({"end": true})

# ------------------------------------------------------------------ somebody stepping in

## `who` cuts in to talk with one of the group: the others turn to them and wait.
func visitor_steps_in(who: Node3D, with: NpcBody) -> void:
	if ended:
		return
	visitor = who
	addressed = with
	for j in _asked.keys():
		_welcome(j)
	if about_id == NpcSocial.hub.id_of(who):
		about_id = ""
		_turns.clear()                               # whatever they were saying about them, they drop it
	for m in members:
		m.glance_at(who.global_position, 0.8)
	NpcSocial.hub.note(with, &"chat", "%s steps in to talk with them" % NpcSocial.hub.name_of(who), who)

## They're done: the group picks up where it left off.
func visitor_leaves() -> void:
	if visitor == null:
		return
	visitor = null
	addressed = null
	if members.size() < 2:
		end()
		return
	_turns.push_front({"role": "any", "line": _line("talk.resume")})
	_pause = _rng.randf_range(0.8, 1.4)
