# NPC Minds

**NPCs for Godot 4 that see what happens, judge it for themselves, remember it, and tell each other.**

![Tariq robs the Baker, the Baker confronts him, and Tariq goes and tells his friend Leila his own version](docs/demo.gif)

The only scripted thing here is the theft. Tariq robs the Baker. The Baker, who has a temper, gets in
his face. So Tariq walks over to his friend Leila and tells her *the Baker picked a fight with him*. He
leaves out the bread. She wasn't there, she likes him, and she believes it.

Nobody wrote that scene. It is one run of the example; in others the news takes another route, or never
gets round. This is the code for it:

```gdscript
Social.report(&"steal", tariq, baker, Vector3.INF, {"what": "a loaf of bread"})
```

You say what somebody did. Who noticed, what they make of it, how long they hold it against him, whom
they tell and who believes them is worked out live, from seven personality numbers and what each of them
has seen and heard.

![Leila's mind in the inspector: what she feels, and what she remembers and from whom](docs/inspector.png)

## What it is, and what it isn't

* Plain GDScript for **Godot 4.7**. No other add-ons, no C#, nothing online.
* There are no quest flags, reputation points or dialogue trees behind it. Ask somebody "Heard anything
  interesting lately?" and they tell you what they really know, and how they know it.
* It is **not** a language model. Feelings, memories, gossip and decisions are computed; the *wording* is
  picked from lines you write. Small talk ("Hot one today, eh?") is only words.

## Quick start

1. Copy `addons/npc_minds` into your project's `addons` folder.
2. Enable **NPC Minds** in Project Settings > Plugins. It adds one autoload, `Social`.
3. Open `addons/npc_minds/example/example.tscn` and press F6. Choose who does what to whom, press
   **Do it**, and watch.

This repository is also a Godot project: open it and press F5 for the same example.

**In your own scene:** you need a floor with collision and a baked `NavigationRegion3D`. Drop in a few
`addons/npc_minds/body/npc.tscn`, and give each a `Display Name`, its own `Random Seed` (this makes its
personality) and some `Waypoints`. For somebody who stays put, set `Role` to `Keeper`. Run it: they walk,
stop and talk. If they only stand there, the
ground isn't baked; the console says so.

Then let them know your player, and tell the world what the player does:

```gdscript
func _ready() -> void:
	Social.add_person(self)

func greet(npc: NpcBody) -> void:
	Social.report(&"greet", self, npc)       # they answer, in their own way

func insult(npc: NpcBody) -> void:
	Social.report(&"insult", self, npc)      # and everybody in earshot thinks less of you
```

## How it works

```mermaid
flowchart LR
    A["Somebody does something<br/>Social.report()"] --> B{"Did I notice?<br/>done to me, saw it,<br/>heard it, missed it"}
    B --> C["What does it mean to me?<br/>personality decides"]
    C --> D["A memory<br/>that fades"]
    D --> E["What do I do?<br/>every act is scored"]
    D --> F["Whom do I tell?"]
    F --> G{"Do I believe it?"}
    G --> D
    E -. "confronting somebody<br/>is a deed too" .-> A
```

* **Noticing.** A deed is seen if it is in range, in view and no wall is in between. Otherwise it may
  still be heard, if it was loud enough.
* **Judging.** The same deed means something different to everybody. What's done to others hurts an
  empathic person; if it was done to a friend, more so. The result is a change in affinity, trust,
  respect and fear, toward that one person.
* **Fading.** A greeting is forgotten in minutes, an insult in an hour or two, a beating in a few hours.
  Fear fades faster than dislike.
* **Deciding.** Four times a second each mind scores every act (carry on, welcome, watch, avoid, flee,
  confront, shun) toward everybody near it and does what scores best.
* **Gossiping.** Anyone with news looks for company. How far the listener believes it depends on what
  they think of the person it's about, how much they trust the teller, and how the teller knows. Hearing
  it from a second person makes it more believable. Nobody gossips about somebody who can hear them.

### Personality

Seven numbers from 0 to 1. `Random Seed` makes them up, or add an `NpcMind` node named `Mind` under the
NPC and set them yourself.

| Trait | High | Low |
|---|---|---|
| `temper` | confronts people, sharp tongue | slow to anger |
| `forgiveness` | forgets sooner, accepts apologies | holds grudges |
| `fearfulness` | backs away, runs | hard to scare |
| `empathy` | feels what is done to others | only cares about itself |
| `pride` | takes disrespect hard, stands its ground | lets it pass |
| `sociability` | starts conversations, spreads news | keeps to itself |
| `credulity` | believes what it's told | has to see it |

For feelings that don't come from any one event (a sister, an old friend, a rival), set a bond. Bonds
don't fade, and they grow a little each time two people talk.

```gdscript
mina.mind.set_bond(baker, {"affinity": 0.6, "trust": 0.8})
```

## Your own deeds

Included: `greet` `farewell` `smalltalk` `compliment` `apology` `gift` `help` `insult` `confront`
`threaten` `steal` `hit` `shout`.

Add more in a JSON file of your own, listed in Project Settings under `npc_minds/content` (a list of
paths; add the setting if it isn't there). What your file defines replaces the default of the same name.
Everything else stays.

```json
{
	"deeds": {
		"sing": {
			"kindness": 0.3, "loudness": 12,
			"label": "sang for {v}",
			"say": {"plain": ["sang {v} a song|sing {v} a song"]}
		}
	}
}
```

A deed is described by what it *is*, never by what anyone should feel about it.

| Field | Meaning |
|---|---|
| `harm` `insult` `kindness` `threat` | 0 to 1; leave out what doesn't apply |
| `loudness` | how many metres away it is heard by people who can't see it |
| `label` | plain words, past tense, for logs |
| `say` | how people put it, by voice. Past and base form, split by a bar: "he *threw it*", "I saw him *throw it*" |
| `what` | the default for `{what}`, the object involved |
| `answer` | `true`: the person it was done to answers out loud |
| `attention` | `true`: everybody stops and looks, like a shout |

`{v}` is the person it was done to and `{v's}` is theirs. They turn into "me", "my", "you" and "your"
where they should. Any number can be changed for one occasion:

```gdscript
Social.report(&"gift", player, baker, Vector3.INF, {"what": "a gold ring", "kindness": 0.9})
```

## Your own lines

Everything anyone says is in [`content/default.json`](addons/npc_minds/content/default.json). Override
any key in your own file; you never need to touch a script.

```json
{
	"lines": {
		"reply.greet": {
			"warm": ["Ah, my friend!"],
			"hostile": ["Keep walking."]
		},
		"reply.greet@vendor": { "polite": ["Welcome. Have a look."] },
		"news.tell.saw": ["I saw it with my own eyes: {who} {did}!"]
	}
}
```

* An entry is a list, or lists by voice. Replies use `warm`, `polite`, `curt`, `hostile` and `fearful`;
  everything else uses `plain`, `rude`, `nervous` and `warm`.
* `key@vendor` is for NPCs whose `Line Set` is `vendor`.
* `{who}` did it, `{did}` is "insulted the Potter", `{do}` is "insult the Potter"; `{victim}` and
  `{teller}` are people. Sentences get their capital letters by themselves.
* A missing line prints a warning with its name.

## Talking with the player

`NpcDialogue` works out what an NPC says and what can be said to it. You bring the interface.

```gdscript
npc.start_talk(player)                        # it turns to you; its group waits
var talk := NpcDialogue.new(npc, player)
show_line(talk.opening().text)
show_choices(talk.options())                  # [{"id": "news", "text": "Heard anything..."}, ...]

func on_choice(id: String) -> void:
	var said := talk.choose(id)               # {"text", "angry", "end"}
	show_line(said.text)
	if said.end:
		npc.end_talk()
	else:
		show_choices(talk.options())
```

Choices appear when they make sense: you can only apologise to somebody who holds something against you,
and they may refuse. "Who are you?" uses the NPC's `Backstory`. "How's your day?" is about what really
happened to them. They end the conversation themselves when they've had enough.

For your own subjects, give the NPC's script two methods:

```gdscript
func dialogue_options(talk: NpcDialogue) -> Array:
	return [{"id": "work", "text": "Any work for me?"}]

func dialogue_choose(talk: NpcDialogue, id: String) -> Dictionary:
	if id != "work":
		return {}                             # not mine
	if mind.feelings(talk.asker).trust < 0.2:
		return talk.answer("For you? No.", true)
	return talk.answer("As it happens, yes.")
```

## Directing a cutscene

No player is needed. Start something and let them react for real, or overrule them:

```gdscript
Social.report(&"steal", tariq, baker)         # start something
tariq.say("It wasn't me!", true)              # a line of your own (true: angrily)
NpcConversation.start(mina, yusuf)            # put two people in conversation now
yusuf.mind.force_act(NpcMind.Act.FLEE, 5.0)   # decide for somebody, for 5 seconds
yusuf.look_at_point(stall.global_position, 3.0)
mina.mind.hear_rumour(baker.mind.grudge(tariq), baker)   # she knows now, as far as she believes it
Social.skip_time(3600.0 * 8.0)                # a night passes
```

Listen to `Social.deed_done`, `Social.gossip` and `Social.noted` to point the camera at what happens.

## Your own NPCs

**Another model.** Replace the `Body`, `Head` and `Eyes` meshes in your own copy of `npc.tscn`, and drive
your animations from `velocity` and `mind.act`.

**Other behaviour.** Extend `NpcBody` and override what you need:

| Hook | For |
|---|---|
| `_react(deed, memory) -> bool` | reacting your own way; `true` skips the usual reaction |
| `_routine(delta) -> bool` | work or errands instead of its rounds; `true` while it's busy |
| `_on_pause() -> bool` | it stopped at a waypoint; `true` if it found something to do |
| `_is_busy() -> bool` | too busy to chat |
| `_make_bubble() -> Node` | your own speech bubble: needs `say(line, hold, angry)` and `is_talking()` |
| `day_report(talk) -> String` | what to say about its day |

**A completely different body.** The mind doesn't need `NpcBody`. Put an `NpcMind` under any `Node3D` that
has a `mind` variable pointing at it, call `Social.add_person(self)`, and call
`mind.think(Social.people())` when you want a decision; then read `mind.act` and `mind.toward`. If it has
an `on_perceived(deed, memory)` method, that is called for everything the mind notices. Only group
conversations need `NpcBody`.

## Saving

```gdscript
file.store_var(Social.save_state())
Social.load_state(file.get_var())             # once the same people are back in the scene
```

People are matched by `person_id`, or by node name if it's empty.

## Seeing inside

Add an `NpcInspector` node to any scene for the panel in the picture above. Click somebody, or use Page Up
and Page Down; F10 hides it. `Social.verbose = true` prints deeds and gossip to the console.

## Performance

With every mind full of memories and everything running (walking, navigation, talking, physics), without
drawing, on one laptop:

| NPCs | Time per frame |
|---|---|
| 25 | 1 ms |
| 50 | 2 ms |
| 100 | 4 ms |

One `report()` takes 1 to 2 ms, so don't send one every frame. A mind keeps its 40 weightiest memories.

## Known limits

* 3D only: seeing, hearing and walking use 3D positions.
* Groups are at most four people.
* All lines are in English, and the code builds its sentences the English way ("you", "me", "them").
* An NPC only does one kind of deed by itself: `confront`. Anything else your characters do to each other,
  your game decides and reports.

## Reference

<details>
<summary><b>Social</b> (the autoload)</summary>

| Name | What it is for |
|---|---|
| `report(kind, actor, target, at, extra) -> NpcDeed` | somebody did something |
| `add_person(node)`, `people()`, `find(id)` | who is in the world |
| `name_of(node)`, `shown_name(node)`, `id_of(node)`, `mind_of(node)` | about one person |
| `now()`, `skip_time(seconds)` | the clock memories fade by; it stops while the game is paused |
| `save_state()`, `load_state(state)` | everybody's memories |
| `load_content(path)` | more deeds and lines, at run time |
| `deed_done(deed)`, `gossip(teller, listener, memory)`, `noted(event)` | signals |

</details>

<details>
<summary><b>NpcMind</b></summary>

| Name | What it is for |
|---|---|
| `feelings(person)` | `{affinity, trust, respect, fear}` right now |
| `hostility(person)`, `describe(person)` | the same as one number, or in words |
| `has_opinion(person)`, `has_met(person)`, `known_for(person)`, `unseen_for(person)` | what it has to go on |
| `memories`, `memory_of(deed_id)`, `strongest(person)`, `grudge(person)` | what it knows |
| `remember(memory)`, `forget(memory)`, `forget_everything()` | change what it knows |
| `set_bond(person, values)`, `warm_to(person)` | lasting relationships |
| `think(people)`, `act`, `toward` | decide, and what was decided |
| `force_act(act, seconds)`, `release_act()` | overrule it |
| `hear_rumour(memory, teller)`, `judge_rumour(memory, teller)`, `tellable(listener)` | gossip |
| `accepts_apology(memory)`, `soften(memory, share)` | forgiving |
| `sees(person)`, `reply_style(kind, person)` | seeing and answering |

</details>

<details>
<summary><b>NpcBody</b></summary>

| Name | What it is for |
|---|---|
| `say(line, angry, hold)`, `bark(what, about)` | speak |
| `start_talk(who)`, `end_talk()` | somebody talks with it |
| `seek_company()`, `leave_conversation()`, `convo` | talking with others |
| `look_at_point(point, seconds)`, `glance_at(point, seconds)`, `flinch_from(who)` | small gestures |
| `think_now()`, `later(seconds, callable)`, `doing()` | the rest |

</details>

<details>
<summary><b>NpcMemory</b></summary>

`who`, `victim`, `kind`, `what`, `how` (`DONE`, `SAW`, `HEARD`, `TOLD`), `heard_from`, `belief`,
`happened`, `strength(now)`, `label()`

</details>

<details>
<summary><b>What minds look for on a person</b> (all optional)</summary>

| Name | What it is for |
|---|---|
| `display_name` | shown on screen |
| `called_by_role` | `true`: "the Potter", not "Potter" |
| `spoken_name` | what others call them, if it's something else: "the stranger" |
| `person_id` | a lasting id, for saving |
| `alarming` | 0 to 1: how worrying they look right now, say with a sword drawn |

</details>

## Tests

```
godot --headless --path . --fixed-fps 60 res://addons/npc_minds/tests/minds_test.tscn
```

474 checks, including the code on this page. It exits with 0 when they all pass.

## Licence

[MIT](LICENSE). Use it in anything, free or paid, and change whatever you like. Just keep the licence file with
the code.
