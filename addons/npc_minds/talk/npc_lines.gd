class_name NpcLines
extends RefCounted
## Every line people say, by key. The words live in the content files (content/*.json, "lines"); the
## minds decide WHICH key and in WHAT voice, never the wording.
##
## An entry is a list of lines, or lists by voice: {"plain": [...], "rude": [...]}. A voice that has
## no lines falls back to "plain" (or "polite"). "key@vendor" is the same line for somebody whose
## `line_set` is "vendor"; without one, "key" is used.
## Lines can hold {tokens}: {who} who did it, {did} "insulted the Potter", {do} "insult the Potter"...

static var book := {}
static var _last := {}           # key -> the line picked last, so nobody repeats themselves

static func merge(lines: Dictionary) -> void:
	book.merge(lines, true)

static func has(key: String, line_set := "") -> bool:
	return book.has(key) or (line_set != "" and book.has("%s@%s" % [key, line_set]))

## Pick a line. `tokens`: what to put in the {braces}. Returns "" if there is no such line.
static func pick(key: String, rng: RandomNumberGenerator, tokens := {}, voice := "plain", line_set := "") -> String:
	var pool := _pool(key, voice, line_set)
	if pool.is_empty():
		if not book.has(key):
			book[key] = []                           # say so once
			push_warning("NPC Minds: no lines for \"%s\": add them to a content file" % key)
		return ""
	var i := rng.randi() % pool.size()
	if pool.size() > 1 and _last.get(key) == pool[i]:
		i = (i + 1) % pool.size()
	_last[key] = pool[i]
	return fill(String(pool[i]), tokens)

static func _pool(key: String, voice: String, line_set: String) -> Array:
	var keys := [key] if line_set == "" else ["%s@%s" % [key, line_set], key]
	var fallback := []
	for k in keys:
		var entry = book.get(k)
		if entry is Array:
			return entry
		if entry is Dictionary:
			if entry.has(voice):
				return entry[voice]
			if fallback.is_empty():
				fallback = entry.get("plain", entry.get("polite", entry.values()[0] if not entry.is_empty() else []))
	return fallback

## Put the tokens in, and start every sentence with a capital ("the Potter told me" at the start of
## a line becomes "The Potter told me").
static func fill(text: String, tokens := {}) -> String:
	for k in tokens:
		text = text.replace("{%s}" % k, str(tokens[k]))
	var out := ""
	var start := true
	for i in text.length():
		var c := text[i]
		if start and c.to_lower() != c.to_upper():
			c = c.to_upper()
			start = false
		elif c in ".!?":
			# not after "...": the sentence is only trailing off
			start = not (c == "." and i > 0 and text[i - 1] == ".")
		elif not c in " \"'":
			start = false
		out += c
	return out
