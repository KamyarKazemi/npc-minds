class_name NpcDialogue
extends RefCounted
## One person (the player) talking with one NPC. There is no dialogue tree: every answer and every
## choice is worked out, at that moment, from what is in the NPC's mind.
##
##   var talk := NpcDialogue.new(npc, player)
##   show(talk.opening().text, talk.options())          # options: [{"id", "text"}]
##   var answer := talk.choose("opinion")               # {"text", "angry", "end"}
##
## What is said is a deed like any other, so it changes the NPC, and whoever overhears it. They end
## it themselves when they've had enough.
##
## Your own topics: give the NPC's body these two methods (the market's vendors sell things so):
##   func dialogue_options(talk) -> Array               # more {"id", "text"} choices; while
##                                                        talk.menu isn't "", the only ones
##   func dialogue_choose(talk, id) -> Dictionary       # the answer, or {} if it isn't yours

const MAX_CHOICES := 8

var npc: Node3D
var mind: NpcMind
var asker: Node3D
var ended := false
## Set it when the asker cut into a group to talk with this NPC: they'll say so.
var interrupted := false
## A submenu: while it isn't "", only dialogue_options() offers choices.
var menu := ""
var rng := RandomNumberGenerator.new()

var _times := {}                     # choice id -> how often it was chosen
var _last := ""
var _told: NpcMemory = null          # the news they last brought up (for "Who told you that?")
var _refused := 0
var _forgiven := false
var _was_angry := false
var _wordings := {}                  # deed id -> how they put it: people don't rephrase every time
var _line_set := ""

func _init(npc_: Node3D, asker_: Node3D) -> void:
	npc = npc_
	asker = asker_
	mind = NpcSocial.hub.mind_of(npc)
	rng.randomize()
	_line_set = String(npc.get("line_set")) if npc.get("line_set") != null else ""

# ------------------------------------------------------------------ for you, and for your own topics

## Their voice toward the asker right now: "rude", "nervous", "warm" or "plain".
func voice() -> String:
	return NpcVoice.of(mind, asker)

## A line by key, in their voice.
func line(key: String, tokens := {}) -> String:
	return NpcLines.pick(key, rng, tokens, voice(), _line_set)

## How they answer a greeting or a goodbye: never friendlier than they have sounded so far.
func _style(kind: StringName) -> String:
	var style := mind.reply_style(kind, asker)
	match voice():
		"nervous": return "fearful"
		"rude": return style if style in ["curt", "hostile"] else "curt"
	return "curt" if _was_angry and style in ["warm", "polite"] else style

func answer(text: String, angry := false, end := false) -> Dictionary:
	return {"text": text, "angry": angry, "end": end}

## Tell the world what the asker just said. ("in_dialogue": they answer here, not over their head.)
func report(kind: StringName, extra := {}) -> void:
	NpcSocial.hub.report(kind, asker, npc, Vector3.INF, extra.merged({"in_dialogue": true}))

func times_asked(id: String) -> int:
	return _times.get(id, 0)

# ------------------------------------------------------------------ the opening

## What they say first.
func opening() -> Dictionary:
	if not interrupted:
		return _first_words()
	var ack := answer(line("dialogue.interrupted"), voice() == "rude")
	if _heavy_grudge() or _striking(asker):
		var more := _first_words()                   # something about you is on their mind
		return answer(ack.text + " " + more.text, more.angry or ack.angry)
	return ack

func _first_words() -> Dictionary:
	var g := _heavy_grudge()
	if g:
		return answer(line("dialogue.open.grudge", _words(g)), voice() != "nervous")
	var m := _striking(asker)
	if m:
		return _account(m, true)
	if not mind.has_met(asker):
		return answer(line("dialogue.open.new", {"who": NpcSocial.hub.name_of(asker)}), voice() == "rude")
	var style := _style(&"greet")
	return answer(NpcLines.pick("reply.greet", rng, {}, style, _line_set), style in ["hostile", "curt"])

func _heavy_grudge() -> NpcMemory:
	var g := mind.grudge(asker)
	return g if g and g.weight(NpcSocial.hub.now()) > 0.25 else null

## Something striking they know about `person` that wasn't done to themselves, or null.
func _striking(person: Node3D, at_least := 0.15) -> NpcMemory:
	var now := NpcSocial.hub.now()
	var id := NpcSocial.hub.id_of(person)
	var best: NpcMemory = null
	for m in mind.memories:
		if m.who_id == id and not m.about_me() and m.interest(now) > (best.interest(now) if best else at_least):
			best = m
	return best

# ------------------------------------------------------------------ the choices

## What the asker can say now: [{"id", "text"}], the most fitting first, goodbye last.
func options() -> Array:
	var theirs: Array = npc.call("dialogue_options", self) if npc.has_method("dialogue_options") else []
	if menu != "":
		return theirs
	var out := []
	if _last == "opinion" and (mind.strongest(asker) or _striking(asker, 0.05)):
		_offer(out, "why")
	if _last == "news" and _told:
		_offer(out, "who_told")
	var g := mind.grudge(asker)
	if g and not _forgiven:
		_offer(out, "apologize", {"did": NpcVoice.tell(g, asker, npc, false, rng).did})
	out.append_array(theirs)
	if times_asked("about") == 0:
		_offer(out, "about")
	if times_asked("day") == 0:
		_offer(out, "day")
	if times_asked("opinion") < 2:
		_offer(out, "opinion")
	if times_asked("news") < 3:
		_offer(out, "news")
	if times_asked("compliment") == 0:
		_offer(out, "compliment")
	_offer(out, "threaten")
	out = out.slice(0, MAX_CHOICES)
	_offer(out, "bye")
	return out

func _offer(out: Array, id: String, tokens := {}) -> void:
	out.append({"id": id, "text": NpcLines.pick("ask." + id, rng, tokens, "plain", _line_set)})

## The asker chose `id`. Returns {"text", "angry", "end"}.
func choose(id: String) -> Dictionary:
	_times[id] = times_asked(id) + 1
	var a: Dictionary = npc.call("dialogue_choose", self, id) if npc.has_method("dialogue_choose") else {}
	if a.is_empty():
		a = _answer_to(id)
	_last = id
	_was_angry = (_was_angry or a.angry) and not _forgiven
	if not a.end and _had_enough():
		a.text += " " + line("dialogue.enough")
		a.end = true
	ended = a.end
	return a

## Has it turned bad enough for them to walk away from it?
func _had_enough() -> bool:
	var nearby: Array[Node3D] = [asker]
	var act := mind.think(nearby, npc.has_method("keeps_post") and npc.call("keeps_post"))
	return act in [NpcMind.Act.FLEE, NpcMind.Act.SHUN] or (mind.hostility(asker) > 0.85 and mind.temper > 0.55)

func _answer_to(id: String) -> Dictionary:
	match id:
		"about": return _about()
		"day": return _day()
		"opinion": return _opinion()
		"why": return _why()
		"news": return _news()
		"who_told": return _who_told()
		"apologize": return _apology()
		"compliment":
			report(&"compliment")
			var f := mind.feelings(asker)
			if f.affinity < -0.3:
				return answer(line("answer.compliment.unwanted"), true)
			return answer(line("answer.compliment"))
		"threaten":
			report(&"threaten")
			var scared := mind.reply_style(&"threaten", asker) == "fearful"
			return answer(line("answer.threaten.afraid" if scared else "answer.threaten"), not scared, not scared and mind.temper > 0.6)
	report(&"farewell")
	var style := _style(&"farewell")
	return answer(NpcLines.pick("reply.farewell", rng, {}, style, _line_set), style in ["hostile", "curt"], true)

# ------------------------------------------------------------------ the answers

## "Who are you?": their name or trade, their `backstory` if you wrote one, a trait that stands out,
## and somebody they really are close to.
func _about() -> Dictionary:
	report(&"smalltalk")
	if mind.feelings(asker).affinity < -0.4:
		return answer(line("answer.about.guarded"), true)
	var parts := [line("answer.about.trade" if npc.get("called_by_role") == true else "answer.about.name", {"name": NpcSocial.hub.shown_name(npc)})]
	var backstory = npc.get("backstory")
	if backstory != null and String(backstory) != "":
		parts.append(String(backstory))
	elif mind.sociability > 0.65:
		parts.append(line("answer.about.chatty"))
	elif mind.fearfulness > 0.65:
		parts.append(line("answer.about.timid"))
	elif mind.pride > 0.65:
		parts.append(line("answer.about.proud"))
	var friend := _friend()
	if friend:
		parts.append(line("answer.about.friend", {"who": NpcSocial.hub.name_of(friend)}))
	return answer(" ".join(parts))

func _friend() -> Node3D:
	var best: Node3D = null
	var liking := 0.25
	for p in NpcSocial.hub.people():
		if p != npc and p != asker and mind.has_opinion(p) and mind.feelings(p).affinity > liking:
			liking = mind.feelings(p).affinity
			best = p
	return best

## "How's your day?": what really happened to them today.
func _day() -> Dictionary:
	report(&"smalltalk")
	var f := mind.feelings(asker)
	if f.affinity < -0.5 and mind.grudge(asker):
		return answer(line("answer.day.ruined"), true)
	if f.fear > 0.35:
		return answer(line("answer.day.afraid"))
	if npc.has_method("day_report"):                 # the body may know more: how business is going
		var more: String = npc.call("day_report", self)
		if more != "":
			return answer(more)
	var now := NpcSocial.hub.now()
	var m := mind.strongest(null, func(x: NpcMemory) -> bool: return x.about_me() and x.who_id != NpcSocial.hub.id_of(asker) and now - x.happened < 3600.0)
	if m:
		return answer(line("answer.day.bad" if m.bad else "answer.day.good", _words(m)), m.bad)
	return answer(line("answer.day.fine" if mind.valence > 0.15 else "answer.day"))

## "What do you think of me?"
func _opinion() -> Dictionary:
	var f := mind.feelings(asker)
	var g := mind.grudge(asker)
	if g and g.weight(NpcSocial.hub.now()) > 0.15:
		return answer(line("answer.opinion.grudge", _words(g)), voice() != "nervous")
	var m := _striking(asker, 0.05)
	if voice() == "nervous":
		return answer(line("answer.opinion.afraid"))
	if not mind.has_met(asker):
		var lead := line("answer.opinion.stranger")
		if m == null:
			return answer(lead + " " + line("answer.opinion.looks"))
		var how := "sure" if m.how != NpcMemory.TOLD or m.belief >= 0.7 else ("unsure" if m.belief >= 0.4 else "doubt")
		if not m.bad:
			return answer(lead + " " + line("answer.opinion.good" if how != "doubt" else "answer.opinion.looks", _words(m)))
		return answer(lead + " " + line("answer.opinion.bad.%s" % ("saw" if m.how == NpcMemory.SAW else how), _words(m)), how == "sure" and voice() == "rude")
	var level := "love" if f.affinity > 0.5 else ("like" if f.affinity > 0.15 else ("hate" if f.affinity < -0.5 else ("dislike" if f.affinity < -0.15 else "neutral")))
	var text := line("answer.opinion." + level)
	if f.trust < -0.3:
		text += " " + line("answer.opinion.distrust")
	if m and m.bad and m.belief >= 0.6 and f.affinity < 0.3:
		text += " " + line("answer.opinion.and_also", _words(m))
	return answer(text, f.affinity < -0.3)

## "Why do you say that?": the memory behind it.
func _why() -> Dictionary:
	var m := mind.strongest(asker)
	if m == null:
		m = _striking(asker, 0.05)
	if m == null:
		return answer(line("answer.why.no_reason"))
	if m.about_me():
		return answer(line("answer.why.bad" if m.bad else "answer.why.good", _words(m)), m.bad)
	if not _wordings.has(m.deed_id):
		return _account(m)
	# they already told you what you did: the reason, not the story again
	var key := String(m.how)
	if m.how == NpcMemory.TOLD:
		key = "told.sure" if m.belief >= 0.7 else ("told.unsure" if m.belief >= 0.4 else "told.doubt")
	return answer(line("answer.why." + key, _words(m)), m.bad and m.belief >= 0.7 and voice() != "nervous")

## "Heard anything?": the best real news they have, about anybody. If it's you, they say so.
func _news() -> Dictionary:
	var now := NpcSocial.hub.now()
	var best: NpcMemory = null
	for m in mind.memories:
		if m.about_me() and m.who_id == NpcSocial.hub.id_of(asker):
			continue                                 # you know what you did to them
		if _wordings.has(m.deed_id) or m.interest(now) <= (best.interest(now) if best else 0.06):
			continue
		best = m
	_told = best
	if best == null:
		return answer(line("answer.news.only_you" if _striking(asker, 0.05) else "answer.news.none"))
	if best.who_id == NpcSocial.hub.id_of(asker):
		return _account(best)
	var key := "answer.news." + String(best.how)
	var text := line(key, _words(best))
	if best.how == NpcMemory.TOLD:
		text += " " + line("answer.news." + ("sure" if best.belief >= 0.7 else ("unsure" if best.belief >= 0.4 else "doubt")), _words(best))
	return answer(text)

func _who_told() -> Dictionary:
	if _told == null:
		return answer(line("answer.who_told.nobody"))
	if _told.how != NpcMemory.TOLD:
		return answer(line("answer.who_told." + ("heard" if _told.how == NpcMemory.HEARD else "saw")))
	var from := _told.heard_from
	var key := "one" if from.size() == 1 else ("two" if from.size() == 2 else "many")
	var t := {"teller": from[0], "teller2": from[mini(1, from.size() - 1)]}
	var sure := "sure" if _told.belief >= 0.7 else ("unsure" if _told.belief >= 0.4 else "doubt")
	return answer(line("answer.who_told." + key, t) + " " + line("answer.who_told." + sure, t))

func _apology() -> Dictionary:
	var g := mind.grudge(asker)
	if g == null:
		return answer(line("answer.apology.no_need"))
	var accepted := mind.accepts_apology(g, _refused)
	report(&"apology")
	if not accepted:
		_refused += 1
		return answer(line("answer.apology.refused"), voice() != "nervous")
	mind.soften(g, 0.55)
	_forgiven = true
	return answer(line("answer.apology.accepted"))

# ------------------------------------------------------------------ what they know, in their words

## The tokens for a memory: {who}, {did}, {do}, {victim}, {teller}. The same deed keeps the same
## wording through the whole talk.
func _words(m: NpcMemory) -> Dictionary:
	if not _wordings.has(m.deed_id):
		var rude := voice() == "rude" or (NpcVoice.short_fuse(mind) and voice() != "nervous")
		var w := NpcVoice.tell(m, npc, asker, rude and m.bad, rng, m.told_by() != "" and m.told_by() == m.victim)
		w["victim"] = m.victim
		w["teller"] = m.told_by() if m.heard_from.size() < 3 else NpcLines.pick("answer.news.everybody", rng)
		_wordings[m.deed_id] = w
	return _wordings[m.deed_id]

## What they say to you about something YOU did: how they know, and whether they believe it.
func _account(m: NpcMemory, first := false) -> Dictionary:
	var w := _words(m)
	var sour := m.bad and voice() != "nervous"
	if m.how != NpcMemory.TOLD:
		var key := "account." + String(m.how) + ("" if m.bad else ".good")
		if first and NpcLines.has(key + ".first", _line_set):
			key += ".first"
		return answer(line(key, w), sour and m.belief > 0.6)
	var text := line("account.told", w)
	if voice() == "nervous":
		return answer(text)                          # frightened people don't accuse you to your face
	var kind := ".bad" if m.bad else ".good"
	var sure := "sure" if m.belief >= 0.7 else ("unsure" if m.belief >= 0.4 else "doubt")
	return answer(text + " " + line("account.told." + sure + kind, w), sour and m.belief >= 0.7)
