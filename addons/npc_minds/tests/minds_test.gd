extends Node3D
## The system's own tests: no game, no player, real asserts. Exit code 0 when everything passes.
##   godot --headless --path . --fixed-fps 60 res://addons/npc_minds/tests/minds_test.tscn

const NPC := preload("res://addons/npc_minds/body/npc.tscn")

var _failed := 0
var _passed := 0
var _errors := ErrorCounter.new()

## A script error anywhere is a failure too, even if every check that did run passed.
class ErrorCounter extends Logger:
	var count := 0
	func _log_error(_f: String, _file: String, _line: int, _code: String, _why: String, _notify: bool, type: int, _trace: Array[ScriptBacktrace]) -> void:
		if true:                                     # warnings too: they mean a missing line or deed
			count += 1

func _ready() -> void:
	OS.add_logger(_errors)
	await get_tree().physics_frame
	for test in get_method_list():
		if String(test.name).begins_with("test_"):
			print("- ", String(test.name).trim_prefix("test_").replace("_", " "))
			await call(test.name)
			await _clear()
	OS.remove_logger(_errors)
	print("%d passed, %d failed, %d script errors" % [_passed, _failed, _errors.count])
	get_tree().quit(1 if _failed + _errors.count else 0)

func check(ok: bool, what: String) -> void:
	if ok:
		_passed += 1
	else:
		_failed += 1
		print("    FAILED: ", what)

## Somebody standing still at `at`, facing the middle, with average traits except those given.
func person(who: String, at: Vector3, traits := {}) -> NpcBody:
	var n: NpcBody = NPC.instantiate()
	n.name = who
	n.display_name = who
	n.position = at
	if at.length() > 0.1:
		n.rotation.y = atan2(at.x, at.z)
	add_child(n)
	n.set_physics_process(false)
	for t in NpcMind.TRAITS:
		n.mind.set(t, traits.get(t, 0.5))
	return n

func _clear() -> void:
	for n in get_children():
		n.queue_free()
	await get_tree().physics_frame
	await get_tree().physics_frame

func _settle() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame

func test_feelings_belong_to_whoever_did_it() -> void:
	var a := person("Ana", Vector3(0, 0, 0))
	var b := person("Ben", Vector3(2, 0, 0))
	var c := person("Cy", Vector3(0, 0, 3))
	await _settle()
	Social.report(&"insult", a, b)
	check(b.mind.feelings(a).affinity < -0.2, "Ben resents Ana")
	check(c.mind.feelings(a).affinity < 0.0, "Cy, who saw it, thinks less of Ana")
	check(is_zero_approx(b.mind.feelings(c).affinity), "and nobody blames Cy")
	check(a.mind.memories.is_empty(), "you don't judge yourself")

func test_seeing_hearing_and_missing_it() -> void:
	var a := person("Ana", Vector3(0, 0, 0))
	var b := person("Ben", Vector3(1, 0, 0))
	var front := person("Front", Vector3(0, 0, 6))
	var back := person("Back", Vector3(0, 0, -6))
	back.rotation.y = 0.0                            # looking the other way
	var far := person("Far", Vector3(0, 0, 60))
	await _settle()
	var d := Social.report(&"hit", a, b)
	check(b.mind.memory_of(d.id).how == NpcMemory.DONE, "done to Ben")
	check(front.mind.memory_of(d.id).how == NpcMemory.SAW, "seen from in front, past the victim's own body")
	check(back.mind.memory_of(d.id).how == NpcMemory.HEARD, "only heard from behind")
	check(far.mind.memory_of(d.id) == null, "not noticed far away")
	check(d.witnesses == 3, "three noticed")

func test_walls_block_the_view() -> void:
	var a := person("Ana", Vector3(0, 0, 0))
	var b := person("Ben", Vector3(1, 0, 0))
	var c := person("Cy", Vector3(0, 0, 12))
	var wall := CSGBox3D.new()
	wall.size = Vector3(10, 4, 0.3)
	wall.position = Vector3(0, 2, 6)
	wall.use_collision = true
	add_child(wall)
	await _settle()
	var d := Social.report(&"insult", a, b)
	check(c.mind.memory_of(d.id) == null, "Cy saw nothing through the wall")

func test_personality_decides() -> void:
	var a := person("Ana", Vector3(0, 0, 0))
	var proud := person("Proud", Vector3(2, 0, 0), {"temper": 0.95, "pride": 0.95, "fearfulness": 0.05})
	var meek := person("Meek", Vector3(-2, 0, 0), {"temper": 0.05, "pride": 0.1, "fearfulness": 0.95})
	await _settle()
	for v in [proud, meek]:
		Social.report(&"threaten", a, v)
	var around: Array[Node3D] = [a]
	check(proud.mind.think(around) == NpcMind.Act.CONFRONT, "the proud one confronts (%s)" % NpcMind.ACT_NAMES[proud.mind.act])
	check(meek.mind.think(around) in [NpcMind.Act.FLEE, NpcMind.Act.AVOID], "the meek one backs away (%s)" % NpcMind.ACT_NAMES[meek.mind.act])
	check(proud.mind.toward == a, "and it is about Ana")

func test_memories_fade() -> void:
	var a := person("Ana", Vector3(0, 0, 0))
	var b := person("Ben", Vector3(2, 0, 0))
	await _settle()
	Social.report(&"insult", a, b)
	var fresh: float = b.mind.feelings(a).affinity
	Social.skip_time(3600.0 * 12.0)
	check(absf(b.mind.feelings(a).affinity) < absf(fresh) * 0.1, "half a day later it hardly matters")

func test_gossip_and_belief() -> void:
	var a := person("Ana", Vector3(50, 0, 0))
	var b := person("Ben", Vector3(51, 0, 0))
	var trusting := person("Trusting", Vector3(0, 0, 0), {"credulity": 0.95})
	var doubter := person("Doubter", Vector3(2, 0, 0), {"credulity": 0.05})
	doubter.mind.set_bond(a, {"affinity": 0.8, "trust": 0.8})
	await _settle()
	var d := Social.report(&"steal", a, b)
	Social.skip_time(1800.0)
	var news := b.mind.tellable(trusting.mind)
	check(news != null and news.deed_id == d.id, "Ben has something to tell")
	var m := trusting.mind.hear_rumour(news, b)
	var n := doubter.mind.hear_rumour(news, b)
	check(m.how == NpcMemory.TOLD and m.told_by() == "Ben", "told by Ben")
	check(m.belief > 0.6 and n.belief < 0.5, "the trusting one believes it (%.2f), Ana's friend doesn't (%.2f)" % [m.belief, n.belief])
	check(is_equal_approx(m.happened, d.time), "they know when it really happened")
	check(trusting.mind.hear_rumour(news, b) == null, "the same news from the same person is no news")
	var before := n.belief
	doubter.mind.hear_rumour(trusting.mind.memory_of(d.id), trusting)
	check(n.belief > before, "from a second person it gets more believable")
	check(a.mind.hear_rumour(news, b) == null, "Ana isn't told about herself")

func test_nobody_gossips_about_you_to_your_face() -> void:
	var a := person("Ana", Vector3(0, 0, 0))
	var b := person("Ben", Vector3(2, 0, 0))
	await _settle()
	Social.report(&"steal", a, b)
	check(b.mind.tellable(a.mind) == null, "Ben has nothing to tell Ana about Ana")

func test_apology() -> void:
	var a := person("Ana", Vector3(0, 0, 0))
	var b := person("Ben", Vector3(2, 0, 0), {"forgiveness": 0.95})
	await _settle()
	Social.report(&"insult", a, b)
	Social.skip_time(600.0)
	var hurt: float = b.mind.feelings(a).affinity
	var talk := NpcDialogue.new(b, a)
	check(talk.options().any(func(o: Dictionary) -> bool: return o.id == "apologize"), "you can apologise when there is something to apologise for")
	talk.choose("apologize")
	check(b.mind.feelings(a).affinity > hurt, "it helps")
	var other := NpcDialogue.new(a, b)
	check(not other.options().any(func(o: Dictionary) -> bool: return o.id == "apologize"), "and not when there isn't")

func test_news_in_dialogue_is_real() -> void:
	var a := person("Ana", Vector3(0, 0, 0))
	var b := person("Ben", Vector3(2, 0, 0))
	var c := person("Cy", Vector3(0, 0, 3))
	await _settle()
	var nothing: String = NpcDialogue.new(c, b).choose("news").text
	Social.report(&"steal", a, b, Vector3.INF, {"what": "a melon"})
	var something: String = NpcDialogue.new(c, b).choose("news").text
	check(not nothing.contains("Ana"), "before: nothing to tell")
	check(something.contains("Ana") and (something.contains("a melon") or something.contains("robbed")), "after: what Cy saw (%s)" % something)

func test_news_is_not_what_you_just_did_to_them() -> void:
	var a := person("Ana", Vector3(0, 0, 0))
	var b := person("Ben", Vector3(2, 0, 0))
	await _settle()
	Social.report(&"gift", a, b)
	var said: String = NpcDialogue.new(b, a).choose("news").text
	check(said != "" and not said.contains("gift"), "Ben doesn't tell Ana about her own gift (%s)" % said)

func test_grammar() -> void:
	var rng := RandomNumberGenerator.new()
	var a := person("Ana", Vector3(0, 0, 0))
	var b := person("Ben", Vector3(2, 0, 0))
	var c := person("Cy", Vector3(0, 0, 3))
	await _settle()
	var d := Social.report(&"threaten", a, b)
	var own := NpcVoice.tell(b.mind.memory_of(d.id), b, a, false, rng)
	var seen := NpcVoice.tell(c.mind.memory_of(d.id), c, b, false, rng)
	check(own.who == "you" and own.did == "threatened me" and own.do == "threaten me", "Ben to Ana: %s" % own)
	check(seen.who == "Ana" and seen.did == "threatened you", "Cy to Ben: %s" % seen)
	check(NpcLines.fill("{x} said so... and left. {x}!", {"x": "the Smith"}) == "The Smith said so... and left. The Smith!", "capitals")

## Every line the code asks for exists, and every {token} in it is one the code fills in.
func test_every_line_is_there() -> void:
	var tokens := RegEx.create_from_string("\\{([^}]*)\\}")
	var known := ["who", "did", "do", "victim", "teller", "teller2", "name", "when"]
	for key in NpcLines.book:
		for t in tokens.search_all(JSON.stringify(NpcLines.book[key])):
			if t.get_string(1) in known or t.get_string(1).begins_with("\""):
				continue
			check(false, "%s uses {%s}" % [key, t.get_string(1)])
	var a := person("Ana", Vector3(0, 0, 0))
	for kind in NpcDeed.book:
		for how in ["none", "once"]:
			var b := person("Ben%s%s" % [kind, how], Vector3(2, 0, 0))
			await _settle()
			if how == "once":
				Social.report(kind, a, b)
			var talk := NpcDialogue.new(b, a)
			check(talk.opening().text != "", "%s: an opening" % kind)
			for id in ["about", "day", "opinion", "why", "news", "who_told", "compliment", "apologize", "threaten", "bye"]:
				var t: String = talk.choose(id).text
				check(t != "" and not t.contains("{") and not t.begins_with(" "), "%s, %s: \"%s\"" % [kind, id, t])
			for o in talk.options():
				check(o.text != "" and not String(o.text).contains("{"), "choice %s" % o)
			b.queue_free()

## The examples in README.md, so they stay true.
func test_readme_examples() -> void:
	var thief := person("Thief", Vector3(1, 0, 0))
	var baker := person("Baker", Vector3(0, 0, 0), {"temper": 0.9, "pride": 0.8})
	var player := CharacterBody3D.new()
	player.name = "Player"
	player.position = Vector3(0, 0, 2)
	add_child(player)
	Social.add_person(player)
	await _settle()
	Social.report(&"steal", thief, baker, Vector3.INF, {"what": "a loaf of bread"})
	check(baker.mind.describe(thief).contains("dislikes"), baker.mind.describe(thief))
	check(baker.mind.grudge(thief).label() == "stole a loaf of bread from Baker", baker.mind.grudge(thief).label())
	baker.mind.set_bond(player, {"affinity": 0.6, "trust": 0.8})
	check(baker.mind.feelings(player).trust == 0.8, "a bond")
	var talk := NpcDialogue.new(baker, player)
	check(talk.opening().text != "" and talk.options().size() > 3, "an opening and choices")
	var said := talk.choose("news")
	check(String(said.text).contains("bread") or String(said.text).contains("robbed"), said.text)
	check(not said.end, "and it goes on")
	NpcDeed.book.merge({"sing": {"kindness": 0.3, "loudness": 12, "label": "sang for {v}"}})
	var song := Social.report(&"sing", player, baker)
	check(baker.mind.memory_of(song.id).label() == "sang for Baker", "a deed of your own")

func test_readme_directing_a_scene() -> void:
	var tariq := person("Tariq", Vector3(1, 0, 0))
	var baker := person("Baker", Vector3(0, 0, 0))
	var mina := person("Mina", Vector3(30, 0, 0))
	var yusuf := person("Yusuf", Vector3(31, 0, 0))
	await _settle()
	Social.report(&"steal", tariq, baker)
	tariq.say("It wasn't me!", true)
	check(tariq.get_node("Speech").is_talking(), "a line of your own")
	var c := NpcConversation.start(mina, yusuf)
	check(mina.convo == c and yusuf.convo == c and yusuf.chat_partner() == mina, "two people in conversation")
	yusuf.mind.force_act(NpcMind.Act.FLEE, 5.0)
	yusuf.think_now()
	check(yusuf.mind.act == NpcMind.Act.FLEE and yusuf.mind.toward == mina, "a forced decision, about the nearest person")
	yusuf.look_at_point(Vector3.ZERO, 3.0)
	mina.glance_at(Vector3.ZERO, 1.0)
	var m := mina.mind.hear_rumour(baker.mind.grudge(tariq), baker)
	check(m != null and m.belief > 0.0, "she knows now")
	var before := Social.now()
	Social.skip_time(3600.0 * 8.0)
	check(Social.now() - before >= 28800.0, "a night passes")
	yusuf.think_now()
	check(yusuf.mind.act != NpcMind.Act.FLEE, "and the forced decision is over")

class Worker extends NpcBody:
	func dialogue_options(_talk: NpcDialogue) -> Array:
		return [{"id": "work", "text": "Any work for me?"}]

	func dialogue_choose(talk: NpcDialogue, id: String) -> Dictionary:
		if id != "work":
			return {}
		if mind.feelings(talk.asker).trust < 0.2:
			return talk.answer("For you? No.", true)
		return talk.answer("As it happens, yes.")

func test_readme_your_own_subjects() -> void:
	var a := person("Ana", Vector3(2, 0, 0))
	var w: NpcBody = NPC.instantiate()
	w.set_script(Worker)
	w.name = "Worker"
	add_child(w)
	await _settle()
	var talk := NpcDialogue.new(w, a)
	check(talk.options().any(func(o: Dictionary) -> bool: return o.id == "work"), "your choice is offered")
	check(talk.choose("work").text.begins_with("For you? No."), "your answer is used")
	w.mind.set_bond(a, {"trust": 0.5})
	check(NpcDialogue.new(w, a).choose("work").text == "As it happens, yes.", "and it can depend on how they feel")
	check(NpcDialogue.new(w, a).choose("about").text != "", "the usual subjects still work")

class Plain extends Node3D:
	var mind: NpcMind
	var noticed := 0
	func on_perceived(_d: NpcDeed, _m: NpcMemory) -> void:
		noticed += 1

func test_readme_a_completely_different_body() -> void:
	var a := person("Ana", Vector3(2, 0, 0))
	var p := Plain.new()
	p.name = "Statue"
	p.mind = NpcMind.new()
	p.mind.temper = 0.95
	p.mind.pride = 0.9
	p.mind.fearfulness = 0.0
	p.add_child(p.mind)
	add_child(p)
	Social.add_person(p)
	await _settle()
	Social.report(&"hit", a, p)
	check(p.noticed == 1, "it is told what it noticed")
	check(p.mind.think(Social.people()) == NpcMind.Act.CONFRONT and p.mind.toward == a, "and can decide")
	check(NpcDialogue.new(p, a).opening().text != "", "and talk")

func test_saving() -> void:
	var a := person("Ana", Vector3(0, 0, 0))
	var b := person("Ben", Vector3(2, 0, 0))
	await _settle()
	Social.report(&"gift", a, b, Vector3.INF, {"what": "a fig"})
	b.mind.set_bond(a, {"affinity": 0.2})
	var feels: float = b.mind.feelings(a).affinity
	var state: Dictionary = str_to_var(var_to_str(Social.save_state()))
	b.mind.forget_everything()
	check(is_zero_approx(b.mind.feelings(a).affinity), "forgotten")
	Social.load_state(state)
	check(is_equal_approx(b.mind.feelings(a).affinity, feels), "and back, exactly")
	check(b.mind.memories[0].label() == "gave Ben a fig", "down to the fig (%s)" % b.mind.memories[0].label())

func test_people_can_disappear() -> void:
	var a := person("Ana", Vector3(0, 0, 0))
	var b := person("Ben", Vector3(1, 0, 0))
	var c := person("Cy", Vector3(0, 0, 1))
	for n in [a, b, c]:
		n.set_physics_process(true)
	await _settle()
	var talk := NpcConversation.start(a, b)
	talk.request_join(c)
	Social.report(&"insult", a, c)
	for n in [a, b]:
		n.think_now()
	a.queue_free()
	for i in 60:
		await get_tree().physics_frame
	check(is_instance_valid(b) and (talk.ended or not talk.members.has(a)), "the talk copes with somebody being freed")
	check(c.mind.memories.size() >= 1, "and they are still remembered")

func test_a_conversation_passes_news_on() -> void:
	var thief := person("Ana", Vector3(40, 0, 0))
	var b := person("Ben", Vector3(0, 0, 0), {"sociability": 0.9})
	var c := person("Cy", Vector3(1, 0, 0))
	await _settle()
	var d := Social.report(&"steal", thief, b)
	check(c.mind.memory_of(d.id) != null, "Cy was near enough to notice")
	c.mind.forget_everything()
	b.set_physics_process(true)
	var talk := NpcConversation.start(b, c)
	for i in 60 * 30:
		await get_tree().physics_frame
		if talk.ended or c.mind.memory_of(d.id):
			break
	check(c.mind.memory_of(d.id) != null and c.mind.memory_of(d.id).how == NpcMemory.TOLD, "Ben told Cy, and Cy knows it second-hand")
	print("    ", talk.transcript)
