extends RefCounted
## Cat Tower's own randomness: integer-only, counter-based and independent of the engine.
##
## Every draw is a pure function of (run seed, stream name, integer parts). Nothing is
## consumed from a shared stream, so one draw never shifts another: adding a weapon
## leaves every other weapon's rolls alone, a new enemy kind leaves spawn entrances
## alone, and consecutive seeds or waves are uncorrelated.
##
## Algorithm (revision Rulesets.RNG_VERSION; see docs/ADR-001-headless.md):
## - mix32 is Chris Wellons' "lowbias32" integer hash (hash-prospector), a bijection
##   on 32-bit words with strong avalanche.
## - A stream name becomes a key with 32-bit FNV-1a, then mix32.
## - absorb(h, v) = mix32(((h ^ v) + 0x9E3779B9) mod 2^32). It is a bijection in v for
##   a fixed h, so distinct parts never collide within one position, and the order of
##   parts matters because h is mixed before the next part goes in.
## - derive(seed, stream, parts) = absorb(...absorb(absorb(key(stream), seed), p0)..., pn).
## - A Random instance is a counter stream: its n-th draw is absorb(key, n).
## - below(n) maps a 32-bit draw to [0, n) by multiply-shift: (x * n) >> 32.
## Seeds and parts are taken modulo 2^32, which is injective for every signed or
## unsigned 32-bit value the sim passes. All arithmetic stays below 2^63, so GDScript's
## signed 64-bit ints never overflow: 32-bit products are built from 16-bit halves.

const Random = preload("res://sim/random.gd")
const Rulesets = preload("res://definitions/rulesets.gd")

## The revision of this algorithm and of the sim's stream layout. Bump
## Rulesets.RNG_VERSION whenever any draw changes; it is part of the content hash.
const VERSION := Rulesets.RNG_VERSION
const MASK := 0xFFFF_FFFF
const GOLDEN := 0x9E37_79B9
const FNV_OFFSET := 0x811C_9DC5
const FNV_PRIME := 0x0100_0193

## Stream names. Each kind of decision draws from its own stream.
const LAYOUT := "layout"  # Board.generate: size, entrances, buildable margins. Parts: level.
const FLOOR_CHOICE := "floor_choice"  # The seed of each offered floor. Parts: wave, offer index.
# The trait of each offered floor (floor_traits rulesets only). Parts: wave, offer index.
const FLOOR_TRAIT := "floor_trait"
const STARTING_KIT := "starting_kit"  # The starting kit's random extra (picked by id).
const SHOP := "shop"  # Shop offers. Parts: wave, reroll count, 0 (first offer) or 1 (the rest).
# The enemy kind of each regular spawn (picked by id). Parts: wave, spawn index.
const WAVE_ROSTER := "wave_roster"
# The entrance of each "any"-entrance spawn. Parts: wave, spawn index.
const SPAWN_ENTRY := "spawn_entry"
const WINDOW := "window"  # The window a flyer enters by (Board.window). Parts: wave, spawn index.
const RAID := "raid"  # Which flank a three-entrance raid opens on. Parts: wave.
# A boss climb's entrance (0) and slot (1) per floor. Parts: wave, floor, 0|1.
const CLIMB := "climb"
const SHOT := "shot"  # A weapon's hit roll. Parts: wave, weapon id, shot number in the wave.
const INJURY := "injury"  # A mob's injury roll against a crew. Parts: wave, enemy id, weapon id.
const BREED := "breed"  # A regular recruit's breed (picked by id). Parts: kitten id.
const PRESTIGE := "prestige"  # The next generation's seed. Parts: generation.
# Human prestige remix (sim/remix.gd), all drawn from the tower's own seed. Parts: generation, then
# 0 for starting stations or 1 for starting weapons (REMIX_KIT).
const REMIX_KIT := "remix_kit"
const REMIX_CATALOG := "remix_catalog"  # The kinds the shop stops selling. Parts: generation.
const REMIX_FEATURED := "remix_featured"  # The featured enemy kind. Parts: generation.

static var _keys: Dictionary[String, int] = {}

var _key: int
var _counter := 0


func _init(key: int = 0) -> void:
	_key = key & MASK


## (a * b) mod 2^32 for 32-bit a and b, without any intermediate reaching 2^63.
static func mul32(a: int, b: int) -> int:
	var a_low := a & 0xFFFF
	var b_low := b & 0xFFFF
	var cross := ((a >> 16) & 0xFFFF) * b_low + a_low * ((b >> 16) & 0xFFFF)
	return (a_low * b_low + ((cross & 0xFFFF) << 16)) & MASK


## The lowbias32 integer hash: a bijection on 32-bit words.
static func mix32(value: int) -> int:
	var x := value & MASK
	x ^= x >> 16
	x = mul32(x, 0x7FEB_352D)
	x ^= x >> 15
	x = mul32(x, 0x846C_A68B)
	x ^= x >> 16
	return x


static func absorb(h: int, value: int) -> int:
	return mix32(((h ^ (value & MASK)) + GOLDEN) & MASK)


## The key of a stream name: FNV-1a over its UTF-8 bytes, then mix32.
static func stream_key(stream: String) -> int:
	var cached: Variant = _keys.get(stream)
	if cached != null:
		return cached
	var h := FNV_OFFSET
	for byte in stream.to_utf8_buffer():
		h = mul32(h ^ byte, FNV_PRIME)
	h = mix32(h)
	_keys[stream] = h
	return h


## A 32-bit value (0 to 2^32 - 1) determined by the seed, the stream and the parts.
static func derive(seed_value: int, stream: String, parts: Array[int] = []) -> int:
	var h := absorb(stream_key(stream), seed_value)
	for part in parts:
		h = absorb(h, part)
	return h


## One draw in [0, n) for n from 1 to 2^31 - 1.
static func roll(seed_value: int, stream: String, parts: Array[int], n: int) -> int:
	return (derive(seed_value, stream, parts) * n) >> 32


## The id (a String) with the lowest score absorb(key, stream_key(id)): rendezvous
## hashing, so every id is equally likely. The order of ids never matters, and adding
## an id changes the pick only when the new id wins, so content additions leave
## unrelated draws alone.
static func pick(key: int, ids: Array) -> String:
	return ranked(key, ids)[0] if not ids.is_empty() else ""


## The ids ordered by their scores under key, for drawing several without replacement.
static func ranked(key: int, ids: Array) -> Array[String]:
	var scored: Array = []
	for id: String in ids:
		scored.append([absorb(key, stream_key(id)), id])
	scored.sort_custom(
		func(a: Array, b: Array) -> bool: return a[0] < b[0] or a[0] == b[0] and a[1] < b[1]
	)
	var result: Array[String] = []
	for entry: Array in scored:
		result.append(entry[1])
	return result


## A counter stream for decisions that take several draws in sequence.
static func sequence(seed_value: int, name: String, parts: Array[int] = []) -> Random:
	return Random.new(derive(seed_value, name, parts))


## A 32-bit value read as a signed 32-bit seed.
static func signed32(value: int) -> int:
	var x := value & MASK
	return x - 0x1_0000_0000 if x >= 0x8000_0000 else x


## The next 32-bit draw of this stream.
func next() -> int:
	var value := absorb(_key, _counter)
	_counter += 1
	return value


## The next draw in [0, n), for n from 1 to 2^31 - 1.
func below(n: int) -> int:
	return (next() * n) >> 32


## The next draw from low to high inclusive.
func between(low: int, high: int) -> int:
	return low + below(high - low + 1)
