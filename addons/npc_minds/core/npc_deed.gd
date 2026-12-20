class_name NpcDeed
extends RefCounted
## Something one person did that others may care about: a greeting, an insult, a gift, a theft.
## Make one with Social.report(). The kinds are data (content/*.json, "deeds"), and each is
## described by what it IS, never by what anybody should feel about it:
##   harm      physical harm or disgust done to the target          0..1
##   insult    disrespect                                           0..1
##   kindness  warmth, generosity, help                             0..1
##   threat    how alarming it is to be near                        0..1
##   loudness  how far away it is heard by those who can't see it   metres
## Each mind turns those numbers into its own feelings through its own personality.

const TRAITS: Array[String] = ["harm", "insult", "kindness", "threat", "loudness"]

## Every kind of deed, by name. Filled from the content files.
static var book := {}

var id := 0
var kind: StringName
var actor: Node3D                ## who did it
var target: Node3D               ## who it was done to, or null
var actor_id := ""
var target_id := ""
var actor_name := ""             ## as spoken: "Tariq", "the Potter"
var target_name := ""
var what := ""                   ## the object involved, if any
var position := Vector3.ZERO
var time := 0.0
var harm := 0.0
var insult := 0.0
var kindness := 0.0
var threat := 0.0
var loudness := 3.0
var witnesses := 0               ## how many minds noticed it
var data := {}                   ## the kind's whole entry, plus what Social.report() was given

## "insulted the Potter"
func label() -> String:
	return label_of(kind, target_name, what)

## A yes/no setting of this kind ("answer", "attention"; see the content files).
func flag(setting: String) -> bool:
	return bool(data.get(setting, false))

## A deed in plain words, with the names filled in.
static func label_of(kind_: StringName, victim: String, what_: String) -> String:
	var entry: Dictionary = book.get(String(kind_), {})
	var thing := what_ if what_ != "" else String(entry.get("what", ""))
	return fill(String(entry.get("label", String(kind_).replace("_", " "))), victim, thing)

## Fill in {v} (the victim), {v's} (theirs) and {what} (the object).
static func fill(text: String, victim: String, what_: String) -> String:
	var v := victim if victim != "" else "someone"
	var own: String = {"me": "my", "you": "your", "them": "their"}.get(v, v + "'s")
	return text.replace("{v's}", own).replace("{v}", v).replace("{what}", what_)
