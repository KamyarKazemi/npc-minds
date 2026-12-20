class_name NpcMind
extends Node
## The mind of one NPC. Add it as a child of the NPC's body. It
##   * PERCEIVES deeds: it learns of one by being the target, by seeing it (in range, in view,
##     nothing in the way) or by only hearing it;
##   * JUDGES each through its own personality, into a memory: how much it now likes, trusts,
##     respects and fears whoever did it, and how long that will last;
##   * FEELS something about each person: every memory of them, weighted by what is left of it;
##   * DECIDES what to do about the people around it by scoring every act and taking the best.
##
## Nothing here is a script or a flag. The same insult makes a proud, short-tempered man step
## forward and a frightened one step back, and both change as their memory of it fades.

const GROUP := &"npc_mind"

enum Act { ROUTINE, WELCOME, WATCH, AVOID, FLEE, CONFRONT, SHUN }
const ACT_NAMES: Array[String] = ["routine", "welcome", "watch", "avoid", "flee", "confront", "shun"]
const TRAITS: Array[String] = ["temper", "forgiveness", "fearfulness", "empathy", "pride", "sociability", "credulity"]
const FEELINGS: Array[String] = ["affinity", "trust", "respect", "fear"]

## How good it feels to just carry on: any other act has to beat this.
const ROUTINE_SCORE := 0.35
## What it is already doing gets this much extra, so it doesn't flicker between close scores.
const INERTIA := 0.08
## Once it backs away from somebody it stays wary at least this long, seconds.
const WARY_FOR := 3.0
const MAX_MEMORIES := 40
const EYE_HEIGHT := 1.6
const CHEST_HEIGHT := 1.2
## It can tell who somebody is from this far, metres.
const RECOGNISE_RANGE := 15.0

@export_group("Personality")
## Quick to anger: confronts rather than avoids, and has a sharp tongue.
@export_range(0, 1) var temper := 0.5
## Lets things go: memories fade sooner, apologies are accepted.
@export_range(0, 1) var forgiveness := 0.5
## Frightened easily: fear rises more, runs sooner.
@export_range(0, 1) var fearfulness := 0.5
## Feels for others: seeing cruelty done to somebody else hits harder.
@export_range(0, 1) var empathy := 0.5
## Takes disrespect hard and stands its ground.
@export_range(0, 1) var pride := 0.5
## Friendly and chatty: welcomes people, starts conversations, passes news on.
@export_range(0, 1) var sociability := 0.5
## Believes what it is told (low: needs to see it with its own eyes).
@export_range(0, 1) var credulity := 0.5
@export_group("Senses")
@export var sight_range := 18.0
## Field of view, degrees.
@export_range(10, 360) var sight_angle := 140.0
## How near somebody must be before it reacts to them, metres.
@export var notice_range := 7.0
## What blocks its view (people never do).
@export_flags_3d_physics var sight_mask := 1

## What it remembers, oldest first. Read it freely; to change it use remember() and forget().
var memories: Array[NpcMemory] = []
## Lasting feelings that don't come from one memory: family, old friends, rivals, and the liking
## that grows from talking together. person id -> {affinity, trust, respect, fear}. See set_bond().
var bonds := {}
var valence := 0.0               ## mood: -1 upset .. +1 pleased
var arousal := 0.0               ## mood: 0 calm .. 1 agitated
var act: Act = Act.ROUTINE       ## what it has decided to do
var toward = null                ## about whom: a Node3D, or null for ROUTINE
var body: Node3D

## For debug views: the last decision's scores, and what they were worked out from.
var act_scores: Array[float] = [0, 0, 0, 0, 0, 0, 0]
var act_inputs := {}

var _about := {}                 # person id -> what it remembers about them, an Array of NpcMemory
var _by_deed := {}               # deed id -> that memory
var _first_seen := {}            # person id -> when it first saw them
var _last_seen := {}
var _wary_until := 0.0
var _forced := -1
var _forced_until := 0.0

func _enter_tree() -> void:
	body = get_parent() as Node3D
	add_to_group(GROUP)

func _process(delta: float) -> void:
	valence = move_toward(valence, 0.0, delta * 0.06)
	arousal *= exp(-delta / 7.0)

## Give it a personality from a seed: different for everybody, the same every time.
func randomize_personality(seed_value: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value * 7919 + 17
	for t in TRAITS:
		set(t, rng.randf_range(0.15, 0.85))

# ------------------------------------------------------------------ feelings

## What it feels about `person` right now: affinity, trust, respect (-1..1) and fear (0..1).
func feelings(person: Node3D) -> Dictionary:
	return feelings_by_id(NpcSocial.hub.id_of(person))

func feelings_by_id(id: String) -> Dictionary:
	var now := NpcSocial.hub.now()
	var bond: Dictionary = bonds.get(id, {})
	var f := {}
	for k in FEELINGS:
		f[k] = float(bond.get(k, 0.0))
	for m: NpcMemory in _about.get(id, []):
		var s := m.strength(now)
		f.affinity += m.affinity * s
		f.trust += m.trust * s
		f.respect += m.respect * s
		f.fear += m.fear * m.fear_strength(now)
	for k in ["affinity", "trust", "respect"]:
		f[k] = clampf(f[k], -1.0, 1.0)
	f.fear = clampf(f.fear, 0.0, 1.0)
	return f

## How hostile it is toward them: 0 not at all .. 1 very.
func hostility(person: Node3D) -> float:
	var f := feelings(person)
	return clampf(-f.affinity * 1.3 + maxf(0.0, -f.trust) * 0.3, 0.0, 1.0)

## Has it any reason to feel something about them?
func has_opinion(person: Node3D) -> bool:
	var id := NpcSocial.hub.id_of(person)
	return bonds.has(id) or _about.has(id)

## Have they dealt with each other directly?
func has_met(person: Node3D) -> bool:
	var id := NpcSocial.hub.id_of(person)
	return bonds.has(id) or _about.get(id, []).any(func(m: NpcMemory) -> bool: return m.about_me())

## A lasting relationship, set by you: a sister, an old friend, a rival.
##   mind.set_bond(brother, {"affinity": 0.6, "trust": 0.8})
func set_bond(person: Node3D, values: Dictionary) -> void:
	bonds[NpcSocial.hub.id_of(person)] = values.duplicate()

## Talking together makes people like each other a little more each time, up to a point.
func warm_to(person: Node3D) -> void:
	var b: Dictionary = bonds.get_or_add(NpcSocial.hub.id_of(person), {})
	for k in ["affinity", "trust"]:
		var v := float(b.get(k, 0.0))
		b[k] = maxf(v, lerpf(v, 0.35, 0.12 * lerpf(0.6, 1.4, sociability)))

## How it feels about them, in words: "dislikes and is wary of Tariq".
func describe(person: Node3D) -> String:
	var f := feelings(person)
	var parts := [
		_word(f.affinity, ["hates", "dislikes", "", "likes", "adores"]),
		_word(f.trust, ["deeply distrusts", "distrusts", "", "trusts", "fully trusts"]),
		"is afraid of" if f.fear > 0.45 else ("is wary of" if f.fear > 0.15 else ""),
	].filter(func(p: String) -> bool: return p != "")
	match parts.size():
		0: return "has no opinion of %s" % NpcSocial.hub.name_of(person)
		3: return "%s, %s and %s %s" % (parts + [NpcSocial.hub.name_of(person)])
	return "%s %s" % [" and ".join(parts), NpcSocial.hub.name_of(person)]

static func _word(v: float, words: Array) -> String:
	return words[clampi(roundi((v + 1.0) * 2.0), 0, 4)] if absf(v) > 0.12 else ""

# ------------------------------------------------------------------ perceiving

## A deed happened. Returns true if this mind noticed it (and now remembers it).
func perceive(d: NpcDeed) -> bool:
	if not is_instance_valid(body) or d.actor == body:
		return false
	var mine := d.target == body
	var dist := body.global_position.distance_to(d.position)
	var saw := mine or _can_see(d.position, dist)
	if not saw and dist > d.loudness:
		return false
	var m := NpcMemory.new()
	m.deed_id = d.id
	m.kind = d.kind
	m.what = d.what
	m.who_id = d.actor_id
	m.who = d.actor_name
	m.victim_id = d.target_id
	m.victim = d.target_name
	m.how = NpcMemory.DONE if mine else (NpcMemory.SAW if saw else NpcMemory.HEARD)
	m.happened = d.time
	m.learned = d.time
	m.belief = 1.0 if saw else 0.8
	_judge(m, d, mine, saw)
	remember(m)
	var how: String = {NpcMemory.DONE: "done to me", NpcMemory.SAW: "saw it", NpcMemory.HEARD: "heard it"}[m.how]
	NpcSocial.hub.note(body, &"notice", "%s: %s %s  (affinity %+.2f, trust %+.2f, fear %+.2f)" % [how, m.who, m.label(), m.affinity, m.trust, m.fear], d.actor)
	if body.has_method("on_perceived"):
		body.call("on_perceived", d, m)
	return true

## Turn what happened into what it means to ME: this is where personality counts.
func _judge(m: NpcMemory, d: NpcDeed, mine: bool, saw: bool) -> void:
	# done to me it counts in full; seen done to others, through empathy; only heard, less
	var share := 1.0 if mine else (0.55 if saw else 0.25)
	var care := 1.0 if mine else lerpf(0.3, 1.0, empathy)
	var hurt := (d.harm * 0.9 + d.insult * 0.6) * care
	var good := d.kindness * 0.9
	if not mine and m.victim_id != "":
		# done to somebody I like it matters more; to somebody I can't stand, less
		var closeness := 1.0 + float(feelings_by_id(m.victim_id).affinity) * 0.6
		hurt *= closeness
		good *= closeness
	m.bad = d.harm * 0.9 + d.insult * 0.6 + d.threat * 0.2 > d.kindness * 0.9
	m.affinity = (good - hurt) * share
	m.trust = (d.kindness * 0.5 - (d.harm * 0.6 + d.threat * 0.3) * care) * share
	m.respect = (d.kindness * 0.2 - d.insult * 0.5 * lerpf(0.5, 1.5, pride) * (1.0 if mine else 0.5) - d.harm * 0.3) * share
	m.fear = d.threat * lerpf(0.3, 1.2, fearfulness) * (1.0 if mine else 0.6) * (1.0 if saw else 0.5)
	# the more serious, the longer it lasts; what was done to others fades sooner
	var severity := maxf(d.harm, maxf(d.insult, d.kindness))
	m.half_life = lerpf(60.0, 14400.0, severity * severity) * lerpf(2.0, 0.4, forgiveness) * (1.0 if mine else 0.2)
	m.fear_half_life = lerpf(20.0, 300.0, d.threat) * lerpf(0.6, 1.6, fearfulness)
	# and the jolt to the mood
	valence = clampf(valence + (d.kindness - hurt) * share, -1.0, 1.0)
	var jolt := (d.threat + d.harm * 0.5 + d.insult * 0.4 * lerpf(0.5, 1.5, temper)) * share * 1.3
	arousal = clampf(maxf(arousal, jolt), 0.0, 1.0)

func remember(m: NpcMemory) -> void:
	memories.append(m)
	_by_deed[m.deed_id] = m
	_about.get_or_add(m.who_id, []).append(m)
	if memories.size() <= MAX_MEMORIES:
		return
	# full: let go of whatever weighs least
	var now := NpcSocial.hub.now()
	var weakest := memories[0]
	for x in memories:
		if x.weight(now) < weakest.weight(now):
			weakest = x
	forget(weakest)

func forget(m: NpcMemory) -> void:
	memories.erase(m)
	_by_deed.erase(m.deed_id)
	var theirs: Array = _about.get(m.who_id, [])
	theirs.erase(m)
	if theirs.is_empty():
		_about.erase(m.who_id)

# ------------------------------------------------------------------ seeing

## Can it see `person` right now? (It also remembers when it did.)
func sees(person: Node3D) -> bool:
	if not can_see(person):
		return false
	var id := NpcSocial.hub.id_of(person)
	_last_seen[id] = NpcSocial.hub.now()
	_first_seen.get_or_add(id, NpcSocial.hub.now())
	return true

## The same without remembering it: for debug views, which must not change anything.
func can_see(person: Node3D) -> bool:
	if not is_instance_valid(person) or person == body:
		return false
	var dist := body.global_position.distance_to(person.global_position)
	return dist <= RECOGNISE_RANGE and _can_see(person.global_position, dist)

## Seconds since it first saw them (0 if it never has).
func known_for(person: Node3D) -> float:
	return NpcSocial.hub.now() - float(_first_seen.get(NpcSocial.hub.id_of(person), NpcSocial.hub.now()))

## Seconds since it last saw them (INF if it never has).
func unseen_for(person: Node3D) -> float:
	return NpcSocial.hub.now() - float(_last_seen.get(NpcSocial.hub.id_of(person), -INF))

func _can_see(point: Vector3, dist: float) -> bool:
	if dist > sight_range or not body.is_inside_tree():
		return false
	var to := point - body.global_position
	to.y = 0.0
	# right beside it, it notices whichever way it faces
	if dist > 2.5 and (-body.global_basis.z).angle_to(to) > deg_to_rad(sight_angle * 0.5):
		return false
	var eyes := body.global_position + Vector3.UP * EYE_HEIGHT
	var aim := point if point.y - body.global_position.y > 0.5 else point + Vector3.UP * CHEST_HEIGHT
	var ray := PhysicsRayQueryParameters3D.create(eyes, aim, sight_mask, NpcSocial.hub.bodies())
	return body.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()

# ------------------------------------------------------------------ what it knows

func memory_of(deed_id: int) -> NpcMemory:
	return _by_deed.get(deed_id)

## The thing that weighs most on it about `person` (null: about anybody), or null if there is
## nothing much. `keep` can filter the memories: func(m: NpcMemory) -> bool.
func strongest(person: Node3D = null, keep := Callable(), at_least := 0.04) -> NpcMemory:
	var now := NpcSocial.hub.now()
	var best: NpcMemory = null
	var best_w := at_least
	for m: NpcMemory in (_about.get(NpcSocial.hub.id_of(person), []) if person else memories):
		if keep.is_valid() and not keep.call(m):
			continue
		var w := m.weight(now) * (1.4 if m.about_me() else 1.0)
		if w > best_w:
			best_w = w
			best = m
	return best

## What it holds against `person`: the worst thing they did to it that still hurts, or null.
func grudge(person: Node3D) -> NpcMemory:
	return strongest(person, func(m: NpcMemory) -> bool: return m.about_me() and m.affinity < 0.0, 0.08)

# ------------------------------------------------------------------ gossip

## The thing most worth telling `listener`: something they don't know, not about themselves, the
## fresher and more striking the better. Null if there is nothing.
func tellable(listener: NpcMind) -> NpcMemory:
	var now := NpcSocial.hub.now()
	var my_name := NpcSocial.hub.name_of(body)
	var listener_id := NpcSocial.hub.id_of(listener.body)
	var best: NpcMemory = null
	var best_v := 0.06
	for m in memories:
		if m.who_id == listener_id:
			continue
		var fresh := 1.0
		var theirs := listener.memory_of(m.deed_id)
		if theirs:
			# only worth repeating to someone who had it second-hand, from somebody else
			if theirs.how != NpcMemory.TOLD or theirs.heard_from.has(my_name):
				continue
			fresh = 0.35
		var v := m.weight(now) * (1.3 if m.about_me() else 1.0) * (0.4 + m.belief) * fresh
		if v > best_v:
			best_v = v
			best = m
	return best

## How badly it wants to tell somebody something: its best news, going stale over 15 minutes.
func news_urge() -> float:
	var now := NpcSocial.hub.now()
	var best := 0.0
	for m in memories:
		best = maxf(best, m.weight(now) * (1.0 - smoothstep(0.0, 900.0, now - m.happened)) * (1.3 if m.about_me() else 1.0))
	return best * lerpf(0.6, 1.4, sociability)

## `teller` told it `news`. It decides how far to believe it, and feels it only that much. Returns
## the new memory, or null if it learned nothing new (the same news from someone else makes it surer).
func hear_rumour(news: NpcMemory, teller: Node3D) -> NpcMemory:
	if news.who_id == NpcSocial.hub.id_of(body):
		return null                                  # it's about me: I know what I did
	var teller_name := NpcSocial.hub.name_of(teller)
	var old := memory_of(news.deed_id)
	if old:
		if old.how == NpcMemory.TOLD and not old.heard_from.has(teller_name):
			old.heard_from.append(teller_name)
			old.set_belief(old.belief + (1.0 - old.belief) * 0.35 * lerpf(0.6, 1.2, credulity))
			NpcSocial.hub.note(body, &"gossip", "heard again, from %s, that %s %s: %s" % [teller_name, old.who, old.label(), belief_words(old.belief)], teller)
		return null
	var m := NpcMemory.new()
	for k in ["deed_id", "kind", "what", "who_id", "who", "victim_id", "victim", "bad", "happened"]:
		m.set(k, news.get(k))
	m.how = NpcMemory.TOLD
	m.heard_from = [teller_name]
	m.learned = NpcSocial.hub.now()
	# how it would move me if I were sure of it, then scaled by how sure I really am
	var personal := news.about_me() or m.victim_id == NpcSocial.hub.id_of(body)
	var feel := lerpf(0.4, 0.75, empathy) * (1.3 if personal else 1.0) / maxf(0.3 + news.belief, 0.5)
	m.affinity = news.affinity * feel
	m.trust = news.trust * feel
	m.respect = news.respect * feel
	m.fear = news.fear * feel * lerpf(0.5, 1.2, fearfulness)
	m.half_life = maxf(300.0, news.half_life * 0.35) * lerpf(1.6, 0.6, forgiveness)
	m.fear_half_life = maxf(30.0, news.fear_half_life * 0.6)
	m.set_belief(judge_rumour(news, teller))
	remember(m)
	NpcSocial.hub.note(body, &"gossip", "heard from %s that %s %s: %s (%d%%)" % [teller_name, m.who, m.label(), belief_words(m.belief), int(m.belief * 100.0)], teller)
	return m

## How far it believes `news` from `teller` (0..1). Its own call, from
##   * what it already thinks of the person it's about: bad news about somebody it dislikes is easy
##     to believe, about somebody it likes hard;
##   * how much it trusts the teller, and whether they are a known chatterbox;
##   * how the teller knows (their own story, or their own eyes) and how sure they are;
##   * how credulous it is.
func judge_rumour(news: NpcMemory, teller: Node3D) -> float:
	var about := feelings_by_id(news.who_id)
	var b := 0.42 + float(about.affinity) * (-0.5 if news.bad else 0.5) + (credulity - 0.5) * 0.5
	b += float(feelings(teller).trust) * 0.3
	if news.about_me():
		b += 0.22
	elif news.how == NpcMemory.SAW:
		b += 0.12
	b += (news.belief - 0.7) * 0.35
	var tm := NpcSocial.hub.mind_of(teller)
	if tm:
		b -= (tm.sociability - 0.5) * 0.2
	return clampf(b, 0.05, 0.97)

static func belief_words(b: float) -> String:
	if b >= 0.95: return "sure of it"
	if b >= 0.7: return "believes it"
	if b >= 0.4: return "not sure"
	if b >= 0.2: return "doubts it"
	return "doesn't believe it"

# ------------------------------------------------------------------ forgiving

## Would it accept an apology for `m`? Forgiving people do so sooner; the worse and fresher it is
## the harder, and each apology it has already refused makes the next count for less.
func accepts_apology(m: NpcMemory, refused_before := 0) -> bool:
	var now := NpcSocial.hub.now()
	var score := forgiveness * 0.9 + clampf(float(feelings_by_id(m.who_id).trust) + 0.5, 0.0, 1.0) * 0.3 + valence * 0.2 \
		- m.weight(now) * 0.8 - refused_before * 0.25 - (1.0 - smoothstep(0.0, 120.0, now - m.learned)) * 0.3
	return score > 0.35

## Let go of part of a grudge (share 0..1).
func soften(m: NpcMemory, share: float) -> void:
	m.affinity *= 1.0 - share
	m.fear *= 1.0 - share
	m.trust *= 1.0 - share * 0.7
	m.respect *= 1.0 - share * 0.7

func forget_everything() -> void:
	memories.clear()
	_by_deed.clear()
	_about.clear()
	bonds.clear()
	_first_seen.clear()
	_last_seen.clear()
	valence = 0.0
	arousal = 0.0
	_forced = -1

# ------------------------------------------------------------------ deciding

## Decide what to do about `people`: score every act toward each of them and take the best one.
## `holds_post`: it has a place to keep (a stall, a gate), so it leaves less readily.
func think(people: Array[Node3D], holds_post := false) -> Act:
	var best := ROUTINE_SCORE + (INERTIA if act == Act.ROUTINE else 0.0)
	var best_act := Act.ROUTINE
	var best_who: Node3D = null
	var most_pressing := -INF
	act_scores = [best, 0, 0, 0, 0, 0, 0]
	act_inputs = {}
	if not is_instance_valid(toward):
		toward = null
	for p in people:
		if p == body or body.global_position.distance_to(p.global_position) > notice_range * 1.4:
			continue
		var is_npc := NpcSocial.hub.mind_of(p) != null
		if is_npc and not has_opinion(p):
			continue                                 # just another face in the crowd
		var inputs := {}
		var s := _score(p, holds_post, is_npc, inputs)
		if act != Act.ROUTINE and p == toward:
			s[act] += INERTIA
		for i in range(1, s.size()):
			if s[i] > most_pressing:
				most_pressing = s[i]
				act_inputs = inputs
				for j in range(1, s.size()):
					act_scores[j] = s[j]
			if s[i] > best:
				best = s[i]
				best_act = i as Act
				best_who = p
	if best_act in [Act.AVOID, Act.FLEE]:
		_wary_until = NpcSocial.hub.now() + WARY_FOR
	elif best_act == Act.ROUTINE and toward and act in [Act.AVOID, Act.FLEE] and NpcSocial.hub.now() < _wary_until:
		best_act = act
		best_who = toward
	if is_forced():
		best_act = _forced as Act
		if best_who == null:
			best_who = _nearest(people)
	act = best_act
	toward = best_who if act != Act.ROUTINE else null
	return act

func _score(p: Node3D, holds_post: bool, is_npc: bool, inputs: Dictionary) -> Array[float]:
	var f := feelings(p)
	var like := clampf(f.affinity, 0.0, 1.0)
	var dislike := clampf(-f.affinity, 0.0, 1.0)
	var distrust := clampf(-f.trust, 0.0, 1.0)
	var dist := body.global_position.distance_to(p.global_position)
	var near := 1.0 - smoothstep(2.0, notice_range * 1.4, dist)
	# what they're doing right now: looking alarming (their `alarming`, 0..1), or rushing at me
	var cue := float(p.get("alarming")) if p.get("alarming") != null else 0.0
	if p is CharacterBody3D:
		var v := (p as CharacterBody3D).velocity
		var to_me := (body.global_position - p.global_position).normalized()
		cue += clampf((Vector2(v.x, v.z).dot(Vector2(to_me.x, to_me.z)) - 2.5) / 3.0, 0.0, 0.3)
	var scared := clampf(f.fear + cue * lerpf(0.4, 1.2, fearfulness) * near, 0.0, 1.5)
	var anger := dislike * lerpf(0.4, 1.3, temper) * (0.5 + arousal)
	inputs.merge({"who": p, "like": like, "dislike": dislike, "distrust": distrust, "fear": scared,
		"anger": anger, "cue": cue, "near": near, "dist": dist})
	var s: Array[float] = [0, 0, 0, 0, 0, 0, 0]
	if not is_npc:                                   # NPCs welcome each other by stopping to talk
		s[Act.WELCOME] = near * (0.2 + like * 0.9 + sociability * 0.25) * (1.0 - scared) * (1.0 - dislike)
	s[Act.WATCH] = near * (scared * 0.8 + distrust * 0.6 + cue) * (1.0 - like * 0.5)
	s[Act.AVOID] = near * (scared * 0.9 + dislike * 0.45) * lerpf(1.2, 0.6, pride) * (0.6 if holds_post else 1.0)
	s[Act.FLEE] = near * scared * scared * (0.5 + arousal) * 1.6 * lerpf(0.6, 1.3, fearfulness) * (0.7 if holds_post else 1.0)
	s[Act.CONFRONT] = near * anger * lerpf(0.6, 1.3, pride) * (1.0 - scared * 0.6)
	s[Act.SHUN] = near * dislike * (1.0 - arousal) * 0.8
	return s

func _nearest(people: Array[Node3D]) -> Node3D:
	var best: Node3D = null
	var best_d := INF
	for p in people:
		var d := body.global_position.distance_to(p.global_position)
		if p != body and d < best_d:
			best_d = d
			best = p
	return best

## Make it do something for `seconds` whatever it wants: cutscenes and debugging.
func force_act(a: Act, seconds: float) -> void:
	_forced = a
	_forced_until = NpcSocial.hub.now() + seconds

func release_act() -> void:
	_forced = -1

func is_forced() -> bool:
	return _forced >= 0 and NpcSocial.hub.now() < _forced_until

# ------------------------------------------------------------------ answering

## How to answer something `from` said: "warm", "polite", "curt", "hostile" or "fearful".
func reply_style(kind: StringName, from: Node3D) -> String:
	var scores := reply_scores(kind, from)
	var best := "polite"
	for k in scores:
		if scores[k] > scores[best]:
			best = k
	return best

func reply_scores(kind: StringName, from: Node3D) -> Dictionary:
	var f := feelings(from)
	var like := clampf(f.affinity, 0.0, 1.0)
	var dislike := clampf(-f.affinity, 0.0, 1.0)
	var was_rude := 1.0 if kind in [&"insult", &"threaten", &"confront"] else 0.0
	return {
		"warm": 0.15 + like * 1.1 + valence * 0.4 + sociability * 0.2 - dislike,
		"polite": 0.45 + float(f.trust) * 0.2 - dislike * 0.8 - f.fear * 0.3,
		"curt": dislike * 0.9 + maxf(-f.trust, 0.0) * 0.4 + was_rude * 0.3 - f.fear * 0.3,
		"hostile": dislike * lerpf(0.4, 1.3, temper) * (0.6 + arousal) + was_rude * 0.25 * pride - f.fear * 0.5,
		"fearful": f.fear * lerpf(0.5, 1.4, fearfulness) * (0.6 + arousal),
	}

# ------------------------------------------------------------------ saving

func save_state() -> Dictionary:
	return {
		"memories": memories.map(func(m: NpcMemory) -> Dictionary: return m.to_dict()),
		"bonds": bonds.duplicate(true),
		"first_seen": _first_seen.duplicate(),
		"last_seen": _last_seen.duplicate(),
	}

func load_state(state: Dictionary) -> void:
	forget_everything()
	for d in state.get("memories", []):
		remember(NpcMemory.from_dict(d))
	bonds = (state.get("bonds", {}) as Dictionary).duplicate(true)
	_first_seen = (state.get("first_seen", {}) as Dictionary).duplicate()
	_last_seen = (state.get("last_seen", {}) as Dictionary).duplicate()
