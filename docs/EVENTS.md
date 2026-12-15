# Events

The simulation reports what happened as events. Each event has a `code`, the `tick` and `phase` it happened in, and named `fields`. The sim only appends events and never reads them, so emitting them cannot change an outcome. `sim/event.gd` defines the class and its `SCHEMA`, and a test checks every emitted event against that schema.

Renderers get events from `Session.take_events()` or `Session.advance()` as `Event` objects. JSONL replies carry each event as a row:

```json
{"tick": 412, "phase": "COMBAT", "code": "enemy_arrived", "args": ["mouse", 92],
 "fields": {"kind": "mouse", "comfort": 92, "id": 7}, "message": "Wind-up mouse reached the Nap Spot. Comfort 92."}
```

`fields` holds the named values, including ids. `args` is the older positional form, kept for the codes that carried it before `fields` existed, and `message` is the localized text. `message` is the copy keyed `event.<code>` in `locale/`, with its named placeholders filled from `fields` (see [LOCALIZATION.md](LOCALIZATION.md)). Every code must have copy in every locale.

Floors in fields are 0-based indices, like the `floors` array and command `floor` arguments. Fields named `floor_number` are 1-based and exist only for display text, and every event with a `floor_number` also carries the 0-based `floor`. Text shows both, as in "floor 1 (index 0)". Enemy and boss ids are unique within a wave. A boss body takes the next id after the wave's scheduled spawns, in encounter order. The shipped boss waves have no regular enemies, so there a boss is id 0. Encounter actors declare the codes only they emit under `events` in `definitions/actors.gd`. Those codes are listed here too.

## Render events

These fire often, up to several times a tick. The text log and replies leave them out unless `CAT_TOWER_LOG=trace`. A Session always returns them.

| Code | Fields | When |
| --- | --- | --- |
| `enemy_spawned` | `id`, `kind`, `cell`, `floor`, `hp` | An enemy enters at its entrance, a Dustball fragment appears where its parent fell, the Moth Queen hatches a moth where she is, or a boss arrives on its first tick. `kind` is `boss` for Chonkinator and `vacuum` for the Vacuum. |
| `enemy_moved` | `id`, `cell`, `index`, `floor`, `burrowed` | An enemy or boss steps onto a new cell. `index` is its position on its path. `burrowed` is true while a burrowing enemy is underground, where weapons and traps cannot reach it. Only cell changes are reported. A Heavyweight's hit knocks an enemy back: it is reported the same way, with a lower `index`. |
| `shot` | `weapon_id`, `target_id`, `hit`, `damage`, `hp` | A crewed weapon fires. A miss has `hit` false and `damage` 0. `hp` is the target's stamina after the shot, and it can be negative after a finishing hit. |
| `splash_damage` | `weapon_id`, `cell`, `damage`, `target_ids` | A weapon crewed by a Dust Buster hits, and the splash damages every other non-flying enemy within 1 tile of the target's `cell`. |
| `bouncer_swipe` | `element_id`, `damage`, `target_ids` | A cushion bouncer's kitten swipes every mob it holds. |
| `boss_contact` | `id`, `element_id`, `kind`, `damage`, `blast`, `total` | Chonkinator collides with a structure on its route and loses `damage` stamina. A mine also blasts him: `blast` is that stamina (0 for other structures; `area_damage` reports it too) and `total` is `damage` plus `blast`. |
| `enemy_removed` | `id`, `reason` | An enemy leaves the board. `reason` is `killed`, `leaked` (it reached the Nap Spot, after `enemy_arrived`) or `split` (it split into fragments, which follow as `enemy_spawned`). An enemy that settles onto the Nap Spot (`enemy_settled`) stays on the board until it is repelled. A defeated boss is `killed`. The last removal of a wave lands on the wave's final tick, before `wave_ended`. |
| `element_destroyed` | `id`, `kind`, `cell`, `floor` | A boss destroys a structure. `boss_destroyed` announces the same thing as text. |
| `buff_started` | `kind`, `until` | A timed consumable (`power`, `slow`, the sushi food buffs or `catnip_scent`) takes effect, or extends a running buff. It holds while the tick is below `until`. |
| `buff_stacked` | `kind`, `stacks`, `max_stacks`, `damage`, `until`: where the ruleset has `buff_stacking`, using `power` while it runs adds a stack of its extra damage (up to `max_stacks`; `damage` is the total now) and restarts the full duration to `until`. It follows `buff_started`, which carries the same `until`. A use at `max_stacks` only restarts the duration. |
| `buff_ended` | `kind` | A buff runs out, on tick `until`. |
| `boss_stage` | `id`, `kind`, `stage` | A boss changes stage: the Vacuum's `approach`, `charging`, `suction`, `recovering`, `cord_exposed` and `unplugged`, and Chonkinator's `occupying`. |

## Text events

These are logged and replied at every level. Fields listed after the semicolon are in `fields` only, not in `args`.

| Code | Fields |
| --- | --- |
| `phase` | `phase` |
| `wave_ended` | `wave`, `kills`, `leaks`, `boss`: how the wave's boss stands when it ends (`""` for a wave without one, `repelled`, `exhausted`, `reached_nap_spot` or `climbing`); `produced`: the station output queued during the wave, by output kind and count (delivered right after, in `delivered` events); the message states it |
| `specialist_trained` | `kind`, `kitten`: a level-3 Academy's recruit was trained as a copy of a boss specialist (`heavyweight`, `dust_buster` or `cord_cutter`) already won this run. It is raised as the recruit joins, just before the `delivered` event that lists it, and the message adds the trick. |
| `final_specialist` | `kitten`: the specialist kitten the final defense added |
| `human_prestige_available`, `chonkinator_milestone` | none |
| `dustball_challenged`, `kingpin_challenged`, `moth_queen_challenged`, `roomba_challenged` | `wave` |
| `human_prestiged` | `generation`; the remix the new tower starts with: `featured` (the enemy kind drawn twice as often and by wave 3), `excluded` (the two shop kinds no longer sold), `stations` (the starting stations), `difficulty_percent` (extra regular wave budget), `boss_percent` (extra boss stamina). The message spells them out. |
| `kitten_recruited` | `kitten`, `breed`: a Kitten Academy recruit joined with this breed (`EconomyData.BREEDS` id). Only where the ruleset has `breeds`; the `delivered` event still lists the kitten IDs. |
| `pierce_damage` | `weapon_id`, `target_id`, `damage`: a Siamese-crewed weapon's hit also struck the next ground enemy behind its target for the same damage. A detail event. |
| `specialist_joined` | `kind`, `kitten`: a boss specialist (`heavyweight`, `dust_buster` or `cord_cutter`) joined after its boss was beaten. On the final wave it replaces `final_specialist`. The message adds the boss source and the trick the kitten brings to its weapon. |
| `dustball_reward`, `kingpin_reward`, `moth_queen_reward`, `roomba_reward` | `fish` |
| `enemy_arrived` | `kind`, `comfort`; `id`, `lost` (the comfort that arrival took) |
| `fish_stolen` | `kind`, `fish`, `left`, `id` |
| `lure_triggered` | `element_id`, `cell`, `kind`, `enemy_id`, `duration` |
| `area_damage` | `element_id`, `kind`, `cell`, `damage`, `target_ids`: a trap such as a mine went off on an enemy that stepped onto its tile and damaged every non-flying enemy within its radius (a mine: 1 tile, rearming 42 ticks later). `target_ids` can be empty. Kills show as `enemy_removed` (render events) |
| `shelf_dropped` | `element_id`, `cell`, `duration`, `target_ids`: a gravity shelf drops, stunning every ground mob in its radius for `duration` ticks (once per wave; bosses and flyers are unaffected) |
| `enemy_held` | `element_id`, `cell`, `kind`, `id` |
| `enemy_flung` | `element_id`, `cell`, `kind`, `enemy_id`, `tiles`: a spring paw threw an enemy `tiles` back along its path, once per paw per enemy. The `enemy_moved` to the lower `index` precedes this event. |
| `enemy_scared` | `element_id`, `cell`, `kind`, `enemy_id`, `ticks`: a suspicious cucumber sent an enemy walking back for `ticks` ticks (`enemy_moved` events with falling `index` follow) |
| `enemy_scratched` | `element_id`, `cell`, `kind`, `enemy_id`, `ticks`, `damage`: a scratching post stopped an enemy for `ticks` ticks and dealt `damage` |
| `gate_opened`, `gate_closed` | `kind`, `id`, `cell`, `floor`, `floor_number`: a toy gate was toggled open or closed |
| `rug_nudged` | `element_id`, `cell`, `kind`, `enemy_id`, `to_cell`: an arrow rug carried an enemy to the tile beside it (`enemy_moved` follows) |
| `pillow_chewing` | `element_id`, `cell`, `kind`, `enemy_id`, `ticks`: the first enemy to step on a pillow wall started chewing it; every enemy that steps on it is held until it is gone |
| `pillow_chewed` | `element_id`, `cell`: a pillow wall was chewed through and removed (`element_destroyed` follows) |
| `dustball_split`, `bunny_split` | `count`; `id` (the parent) |
| `moth_queen_hatched` | `count`, `id` (the Moth Queen) |
| `trap_disarmed` | `kind`, `cell`, `enemy_kind`, `enemy_id`; `element_id` |
| `trap_stomped` | `kind`, `cell`, `enemy_kind`, `enemy_id`, `element_id`, `until`: a slipper flattened the trap; it neither triggers nor slows anyone before tick `until` |
| `trap_recovered` | `kind`, `cell`, `element_id`: a stomped trap works again |
| `sock_partner_hastened` | `id` (the repelled sock), `partner` (the sock that now runs faster, possibly still to spawn), `speed_percent` |
| `roomba_rammed` | `id` (the Roomba), `kind`, `floor`, `floor_number`, `cell`: the production station it destroyed for good (a `boss_destroyed` and `element_destroyed` follow) |
| `enemy_settled` | `kind`, `drain`, `interval`; `id` |
| `dustball_escaped` | none; `id` |
| `kingpin_escaped`, `moth_queen_escaped`, `roomba_escaped` | `id` |
| `kitten_injured` | `kitten`, `duration`; `until`, `weapon_id` (-1 when no weapon was involved) |
| `weapon_unmanned` | `weapon_id`, `kind`, `floor`, `floor_number`, `kitten`: right after `kitten_injured`, when no healthy kitten was free to take over the weapon `kitten` crewed. It will not fire until one is. |
| `comfort_low` | `comfort`, `threshold`, `item`, `stock`: on the combat tick comfort falls to or below a warning level (40, then 20, percent of full comfort, `COMFORT_WARNING_PERCENTS` in `definitions/tower.gd`), once per crossing. When one tick crosses both, only the lower `threshold` is reported. `item` is the comfort consumable (`comfort`) and `stock` how many the player holds; the message shows its `use` command when `stock` is above zero, and names the consumable and where the next one comes from when it is zero. `item` is empty in a campaign with no comfort consumable, and the message then only states the comfort. |
| `comfort_restored` | `from`, `to`: comfort refilled to full when a fifth wave ended (not the final wave), emitted just before the floor choice opens. `from` is the comfort the wave ended with. |
| `battle_moved` | `floor`, `floor_number`, `dormant_floors`, `comfort`, `dormant_crew`, `released`, `routes`, `pack_up`: in `EXPANSION`, after `choose_floor`. The new floor (index `floor`) is the battlefield; the `dormant_floors` older floors are dormant except when a boss climbs through them, and their production keeps running. `comfort` is the comfort after the refill that happened when the fifth wave ended (see `wave_ended`; the floor choice already shows it). `released` counts the automatic crews of those floors released by this move (one `crew_released` event each, right after this one); `dormant_crew` counts the kittens still posted there, all by `assign`. `routes` lists each entrance of the new floor as `{entry, kind, steps}`: its cell, `main` or `flank`, and the length in steps of its shortest route to the Nap Spot (-1 when walls close it). `pack_up` holds what `pack_up` could move to storage from the dormant floors, as `items`, `scrap_min`, `scrap_max`, `scrap` (in stock) and `free_storage`, or `{}` when the rules lack `pack_up` or no dormant floor holds a weapon or trap. |
| `crew_released` | `kitten`, `kind`, `id`, `floor`, `floor_number`: `choose_floor` released a kitten whose post on a now-dormant floor was set automatically; it is idle. Posts set by `assign` stay. Automatic crewing then fills weapons without a kitten on the newest floor only. |
| `floor_undefended` | `floor`, `floor_number`, `dormant_crew`: in `PREPARATION`, after `start_wave`, when no crewed weapon on the active floor can fire. `dormant_crew` counts kittens still crewing lower floors. A warning: the wave starts anyway. |
| `weapons_unmanned` | `floor`, `floor_number`, `ids`, `idle_kittens`, `dormant_crew`: in `PREPARATION`, after `start_wave`, listing the active floor's weapons without a kitten (`ids`), with the idle healthy kittens and the kittens crewing lower floors. |
| `boss_takes_part` | `kind` (the boss actor), `stamina`, `capabilities` (codes read from the actor's stages, `ActorData.capabilities`: for the Vacuum `stage_cycle`, `stage_noise`, `stage_suck_trap`, `stage_command`, `stage_immune`; empty for Chonkinator): in `PREPARATION`, after `start_wave`, once for each boss that takes part in the wave. The same codes are listed in the wave preview's `capabilities` and on the `boss_*_wave` alerts. |
| `run_lost` | `wave`, `cause`, `kind`, `comfort`: in `RESOLUTION`, once, when comfort reaches 0 and the run goes to `FAILURE`, after `wave_ended`. `cause` is `arrival` (`kind` reached the Nap Spot on that tick), `settled` (`kind` was settled on it), `boss` (`kind` occupied it) or `""` when none of these is on the board. |
| `enemy_debut` | `kind`, `capabilities` (capability codes): in `PREPARATION`, after `start_wave`, once per enemy kind the first wave whose regular schedule fields it. The message names the kind and spells out its capabilities. Derived from the seed and ruleset alone (`Combat.debut_events`), so it needs no saved state and replays and fast-forwards identically. |
| `kitten_recovered`, `kitten_displaced` | `kitten` |
| `kitten_promoted` | `kitten`, `xp`: a kill brought a kitten to `VETERAN_XP` experience, which makes it a veteran (the `rank` in `inspect`; `role` stays `regular`). |
| `crew_moved` | `kitten`, `kind`, `id`, `floor`, `floor_number`, `from_kind`, `from_id`, `from_floor`, `from_floor_number`: automatic crewing took a kitten off a weapon on a dormant floor (`from_*`) and put it on a weapon without a kitten on the newest floor, when no healthy kitten was idle. An explicit `assign` is never moved. |
| `boss_destroyed` | `kind`, `cell`; `id`, `floor`, `floor_number` (the floor it stood on). Every structure a boss destroys gets its own `boss_destroyed` and `element_destroyed`; the cell or station slot is free again. |
| `boss_floor` | `floor_number`; `floor` |
| `boss_occupies`, `boss_exhausted` | none |
| `laser_chase_started` | `id`, `ticks`, `stamina`, `hp`: a laser pointer (`used` comes first) makes Chonkinator (`id`) chase the red dot for `ticks` ticks, costing `stamina`; `hp` is his stamina after it. He neither climbs, collides nor naps meanwhile. |
| `laser_chase_ended` | `id`: the chase is over, after its `ticks`, or because he was exhausted (it then comes right before `boss_exhausted`). He climbs on from where he stood. |
| `vacuum_approach`, `vacuum_charging`, `vacuum_suction`, `vacuum_recovering`, `vacuum_cord_exposed`, `vacuum_unplugged` | none |
| `vacuum_stamina_depleted` | none: the Vacuum's stamina reached 0. From the next tick its suction stops draining comfort (the stage still runs to its end, then the cord shows). |
| `vacuum_noise_started` | `percent`: the Vacuum starts charging and its noise makes every weapon wait `percent` percent longer between shots (a `mul_percent` 150 modifier on `interval`) until `vacuum_noise_ended`, which comes as the charging stage ends. |
| `vacuum_noise_ended` | none |
| `vacuum_trap_sucked` | `id`, `kind`, `cell`, `floor` (index): as suction starts, the Vacuum sucks up the nearest unmanned trap or structure (`vacuum_suckable` elements) within 3 tiles of its body, lowest `id` on a tie. It is removed for good with no refund, followed by its `element_destroyed`; there is no `boss_destroyed`. Nothing is reported when none is in range. |
| alerts entry `vacuum_cord_exposed` | Not an event: while the Vacuum's cord is exposed (from `vacuum_cord_exposed` until `vacuum_unplugged` or the end of the wave; the exposure has no timer) the inspection's `alerts` holds this entry with `kind`, `floor` (index), `cell`, `command` (`unplug`), `amount` and `every` (the motor's comfort drain). |
| `used` | `kind`, `until`; `stacks`: the stacks now running for a stackable buff (1 for any other item). `until` is the tick the effect holds until: a timed item's buff, or for the laser pointer the tick its chase ends (0 for the other instant items). The message adds the effect. |
| `buy`, `reserve`, `claim`, `reservation_lapsed` | `kind`. The reply fields of `buy` also carry `price`; its message states the price and that the item went to storage. |
| `storage_expanded` | `slots` (the slots the production milestone added), `capacity` (the capacity now); the message names the 12 crafted mines that trigger it |
| `shop_refreshed` | `price`: a reroll replaced every offer and cost this many fish; `unchanged`: how many slots offer the same kind as before; `slots`: how many offers there are. |
| `shop_stocked` | `wave`, `offers`: the shop was redrawn for this wave when its Conclave opened (after the first one of a run); `offers` lists the kinds in the slots, in slot order. The message names each slot with its offer, since every slot holds a new one. A reroll uses `shop_refreshed`. |
| `treat_milestone` | `kitten`: the first treat milestone added one comfort refill (restores comfort to full) and this specialist kitten; `item`: the consumable it added (`comfort`) |
| `storage_upgraded` | `capacity` |
| `surplus_sold` | `kind`, `fish` |
| `stock_overflow` | `kind`, `units`, `fish`: where the ruleset has `consumable_cap`, a station, delivery or milestone would have raised the stock of consumable `kind` above `CONSUMABLE_CAP` (10); the `units` that did not fit became `fish` (1 per unit) instead. |
| `placed` | `kind`, `floor_number`, `cell`, `id`, `level`; `floor` |
| `upgrade` | `kind`, `floor_number`, `id`, `level`; `floor` |
| `assign` | `kind`, `floor_number`; `id`, `kitten`, `floor` |
| `crew_removed` | `kind`, `floor_number`, `id`, `floor`: an item lost its kitten, by `assign` with kitten -1, by an `assign` that put its kitten on another weapon, or when automatic crewing released a dormant floor's crew |
| `crew_assigned` | `kind`, `floor_number`, `id`, `floor`, `kitten`, `previous`: automatic crewing put `kitten` on a weapon (`previous` is the kitten it had, -1 for none). It follows `placed`, a wave's start, a kitten's recovery or a kitten stepping in for an injured one, so a `kitten` field read earlier from a result is superseded by it |
| `placed_without_crew` | `kind`, `floor_number`, `id`, `floor`, `idle_kittens`: right after `placed`, a weapon that needs crew got no kitten |
| `relocate` | `kind`, `floor_number`; `id`, `cell`, `floor` |
| `platform_built` | `floor`, `floor_number`, `cell`: a platform made that cell buildable for the rest of the run. It follows `used` with `kind` `platform`. |
| `demolish` | `kind`, `floor_number`; `id`, `floor`, `refund` (the fish refunded). The reply carries `refund_fish` and `refund_scrap`: half the fish the item cost (base price plus the fish of each upgrade it received, rounded down, at least 1) and all the scrap its upgrades cost, or in the v0.1 rules half the base price and no scrap (`inspect` `demolish.refunds_upgrades` says which). A saved event without `refund` states that the item is removed, not returned to storage, and the refund. |
| `packed_up` | `kind`, `id`, `floor`, `floor_number`, `level`, `scrap_spent`, `scrap_left`: A weapon or trap returned to storage with its `level`. V1 emits this during `RESOLUTION` for every defender recovered on floor clear with `scrap_spent` equal to zero. A manual `pack_up` spends scrap. Only rulesets with `pack_up`. |
| `production_upgraded` | `kind`, `level`; `id`, `floor`, `produced`, `every`, `interval`: station `id` on floor index `floor` reached `level` at its `produced`-th production (a level every `every` productions, never a loss; two stations of one kind level on their own counts) and now produces every `interval` ticks. |
| `wave_earned` | `wave`, `fish`; `kills`, `no_arrival_bonus`. Fish includes 3 for the wave, 1 per complete group of 3 kills in descending V1 (1 per kill in other modes), and 2 when no enemy reached the Nap Spot. Drafty floors add 1 per kill. |
| `comfort_milestone` | `treats`, `item`: the consumable the milestone added (`comfort`) |
| `delivered` | `count`, `kind`; `station`: the station kind that made it (`EconomyData.producer`: recruit and academy, intel and ranger, scrap and cardboard, power and kitchen). `floors`: the floor indexes that hold a station of that kind; `kittens`: the IDs of the kittens a recruit delivery added (empty otherwise). |
| `delivery_filled_storage` | `used`, `capacity` |

A session adds `phase` events of its own: `PAUSED` when it pauses and `COMBAT` when it resumes.

## Reading state

`Session.view()` (and `Run.view()`) returns the live typed `RunState` without copying it, for renderers that read it every frame. `Session.last_combat()` returns the combat of the wave that ended last, so the final kills and the empty board stay readable until the next `start_wave`. Both are shared with the simulation, so a caller must never change them. Commands are the only way to change a run. `last_combat` is not part of the state, its hash or its saves, so a loaded run starts without it. `inspect()` is unchanged. It is the redacted JSON copy that players and agents see. Its `active_floor` is the index of the floor the current or next wave is fought on (the last in `floors`); the localized inspection adds `active_floor_note`.
