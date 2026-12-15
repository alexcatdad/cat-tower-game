extends RefCounted
## The consumable stock cap: where the ruleset has consumable_cap, no stock holds more than
## EconomyData.CONSUMABLE_CAP. Units a station, a delivery or a milestone would add above it are
## converted into fish instead, and buying one at the cap is refused.

const Data = preload("res://definitions/economy.gd")
const RunState = preload("res://sim/state/run_state.gd")
const Event = preload("res://sim/event.gd")


## True when this ruleset caps stocks and the stock of kind (a consumable) is already full.
static func at_cap(s: RunState, kind: String) -> bool:
	return (
		s.ruleset.consumable_cap
		and s.consumables.has(kind)
		and s.consumables[kind] >= Data.CONSUMABLE_CAP
	)


## Adds count units of a consumable to the stock. Under the cap the surplus is paid in fish
## (stock_overflow); without it every unit is kept.
static func add(s: RunState, kind: String, count: int) -> void:
	var held: int = s.consumables.get(kind, 0)
	if not s.ruleset.consumable_cap:
		s.consumables[kind] = held + count
		return
	var kept := clampi(Data.CONSUMABLE_CAP - held, 0, count)
	s.consumables[kind] = held + kept
	var units := count - kept
	if units <= 0:
		return
	var fish := units * Data.CONSUMABLE_OVERFLOW_FISH
	s.fish += fish
	s.events.append(Event.new("stock_overflow", {"kind": kind, "units": units, "fish": fish}))
