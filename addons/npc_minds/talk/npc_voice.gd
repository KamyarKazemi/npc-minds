class_name NpcVoice
extends RefCounted
## How somebody talks to somebody else right now:
##   rude     they dislike them and have the temper or pride to show it
##   nervous  they are afraid of them
##   warm     they like them, or are simply friendly
##   plain    everyone else
## and how they put a deed into words: an angry man and a polite one tell the same story differently.

const VOICES: Array[String] = ["rude", "nervous", "warm", "plain"]
const SHORT_FUSE := 0.62

static func of(mind: NpcMind, to: Node3D) -> String:
	var s := scores(mind, to)
	var best := "plain"
	for k in VOICES:
		if s[k] > s[best]:
			best = k
	# a short fuse has an edge with anyone they don't actually like
	if best == "plain" and short_fuse(mind) and float(mind.feelings(to).affinity) < 0.15:
		return "rude"
	return best

static func scores(mind: NpcMind, to: Node3D) -> Dictionary:
	var f := mind.feelings(to)
	var dislike := clampf(-f.affinity, 0.0, 1.0)
	var like := clampf(f.affinity, 0.0, 1.0)
	return {
		"rude": dislike * lerpf(0.5, 1.4, mind.temper) * lerpf(0.8, 1.3, mind.pride) * (0.8 + mind.arousal * 0.5) + (mind.temper - 0.6) * 0.3 - f.fear * 0.9,
		"nervous": f.fear * lerpf(0.7, 1.5, mind.fearfulness) + (mind.fearfulness - 0.7) * 0.2,
		"warm": like * 1.1 + (mind.sociability - 0.5) * 0.9 - dislike * 0.8,
		"plain": 0.3,
	}

## Sharp-tongued even when calm.
static func short_fuse(mind: NpcMind) -> bool:
	return mind.temper > SHORT_FUSE

## What somebody did, as `speaker` would say it to `listener` (null: nobody in particular):
##   {"who": "Tariq", "did": "insulted me", "do": "insult me"}
## "you" and "me" are used where they belong. `by_victim`: the story came from the victim, so they
## are "them" ("The Potter told me Tariq insulted them").
static func tell(m: NpcMemory, speaker: Node3D, listener: Node3D, rude: bool, rng: RandomNumberGenerator, by_victim := false) -> Dictionary:
	var listener_id := NpcSocial.hub.id_of(listener)
	var victim := m.victim
	if m.victim_id != "":
		if m.victim_id == NpcSocial.hub.id_of(speaker):
			victim = "me"
		elif m.victim_id == listener_id:
			victim = "you"
		elif by_victim:
			victim = "them"
	var entry: Dictionary = NpcDeed.book.get(String(m.kind), {})
	var ways: Dictionary = entry.get("say", {})
	var pool: Array = ways.get("rude" if rude and ways.has("rude") else "plain", [])
	var way := String(pool[rng.randi() % pool.size()]) if not pool.is_empty() else String(entry.get("label", String(m.kind)))
	var what := m.what if m.what != "" else String(entry.get("what", ""))
	var forms := NpcDeed.fill(way, victim, what).split("|")
	return {"who": "you" if m.who_id == listener_id and listener_id != "" else m.who, "did": forms[0], "do": forms[-1]}
