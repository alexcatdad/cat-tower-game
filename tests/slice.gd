extends RefCounted
## The smoke slice of the stress and fuzz suites. `just verify` sets CAT_TOWER_SMOKE=1 so the
## gating run keeps a fast, deterministic sample of each long suite; with it unset (`just test`,
## `just test-slow`, `just fuzz-soak`) every suite runs in full. See docs/TESTING.md.

const VARIABLE := "CAT_TOWER_SMOKE"


static func smoke() -> bool:
	return not OS.get_environment(VARIABLE).is_empty()


## Every item in full runs; in the smoke slice, only the first `count` of them.
static func first(items: Array, count: int) -> Array:
	if not smoke() or items.size() <= count:
		return items
	return items.slice(0, count)
