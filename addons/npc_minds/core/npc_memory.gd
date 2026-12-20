class_name NpcMemory
extends RefCounted
## One thing a mind remembers about somebody: what they did, to whom, how this mind came to know
## it, how sure it is, and how it made it feel. Memories fade; serious ones fade slowly.

const DONE := &"done"     ## it was done to me
const SAW := &"saw"       ## I saw it
const HEARD := &"heard"   ## I was near enough to hear it happen
const TOLD := &"told"     ## somebody told me

var deed_id := 0                     ## which deed (the same news is never learned twice)
var kind: StringName                 ## the deed's kind: &"insult", &"gift"...
var what := ""                       ## the object involved, if any ("a pouch of cumin")
var who_id := ""                     ## who did it (a person id)
var who := ""                        ## their name as spoken ("Tariq", "the Potter")
var victim_id := ""                  ## who it was done to, or ""
var victim := ""                     ## their name as spoken, or ""
var how: StringName = SAW            ## how I know: DONE, SAW, HEARD or TOLD
var heard_from: Array[String] = []   ## everyone who told me, the first teller first
var happened := 0.0                  ## when it happened (Social clock)
var learned := 0.0                   ## when I learned of it (it fades from here)
var belief := 1.0                    ## how sure I am that it happened, 0..1
var bad := false                     ## a bad thing to do, whatever I make of it

var affinity := 0.0                  ## what it did to my feelings toward whoever did it
var trust := 0.0
var respect := 0.0
var fear := 0.0
var half_life := 600.0               ## seconds until half of affinity, trust and respect is gone
var fear_half_life := 60.0           ## seconds until half of the fear is gone

const _SAVED: Array[String] = ["deed_id", "kind", "what", "who_id", "who", "victim_id", "victim", "how", "heard_from",
	"happened", "learned", "belief", "bad", "affinity", "trust", "respect", "fear", "half_life", "fear_half_life"]

## Was it done to the one who remembers it?
func about_me() -> bool:
	return how == DONE

## Who told me first, or "".
func told_by() -> String:
	return heard_from[0] if not heard_from.is_empty() else ""

## How much of the feeling is left (1 fresh .. 0 gone).
func strength(now: float) -> float:
	return pow(0.5, maxf(0.0, now - learned) / maxf(half_life, 0.001))

## How much of the fear is left (fear fades on its own, faster clock).
func fear_strength(now: float) -> float:
	return pow(0.5, maxf(0.0, now - learned) / maxf(fear_half_life, 0.001))

## How much it still weighs on me, for or against.
func weight(now: float) -> float:
	return absf(affinity) * strength(now) + fear * 0.5 * fear_strength(now)

## How striking it is as news, even if I doubt it (belief taken back out).
func interest(now: float) -> float:
	return (absf(affinity) + fear * 0.5) / (0.3 + belief) * strength(now)

## Changing how sure I am changes how much I feel it. Even a rumour I doubt leaves a small mark.
func set_belief(b: float) -> void:
	scale_feelings((0.3 + b) / (0.3 + belief))
	belief = b

func scale_feelings(k: float) -> void:
	affinity *= k
	trust *= k
	respect *= k
	fear *= k

## "insulted the Potter": plain words, for logs and debug views.
func label() -> String:
	return NpcDeed.label_of(kind, victim, what)

func to_dict() -> Dictionary:
	var d := {}
	for k in _SAVED:
		d[k] = get(k)
	return d

static func from_dict(d: Dictionary) -> NpcMemory:
	var m := NpcMemory.new()
	for k in _SAVED:
		if k == "heard_from":
			m.heard_from.assign(d.get(k, []))
		elif d.has(k):
			m.set(k, d[k])
	return m
