## Tiles and boards

Each floor is a small grid that grows with the floor's level: about 10 to 12 tiles wide and 6 to 8 tall on the first floor, a tile more each way per floor. Mobs walk in from the left edge toward the Nap Spot near the right edge.

### Floor tile (`floor`)

- **Name:** Floor tile / Dală
- **Role:** A buildable cell inside the floor. Walls, traps, weapons and the bouncer are placed here; mobs walk across the open ones.
- **Silhouette:** One raised square block of fuzzy carpet with rounded pillowy edges and a short side thickness on the two front faces, as in `01-tactical-view.png`, read from the tactical 2:1 dimetric isometric view.
- **Colors and materials:** A faint grid seam so cells stay countable. Each floor of the tower has its own floor covering so the player always knows which floor they are looking at: floor 1 lavender `carpet_lavender` and beige `carpet_beige` carpet squares as in `01-tactical-view.png`, floor 2 warm honey wooden boards, floor 3 a woven rug, floor 4 glazed tiles, floor 5 a woven `sisal` mat. The standard campaign uses the first three. Endurance floors 6 to 10 reuse coverings 1 to 5 in the same order with the alternate edge trim (see Perimeter), so no two floors in one tower look the same. Each covering is a neutral texture recoloured by an image filter or shader tint, so floors and variants can have as many colour styles as needed.
- **Status (2026-12-05):** on the lane rules (V1) a layout floor shows its painted plate and this tile is drawn only where no plate is shown (`game/view/floor_tiles.gd`); the older campaigns' use of it was not re-checked.
- **States to show:** Empty, hover or valid placement (soft warm outline), invalid placement (red outline, used when a wall would seal every route), on the current route (faint paw-print trail), and rubble left where Chonkinator destroyed an element (scattered cardboard bits, buildable again).
- **Facing:** None.
- **Concept image:** `visual-references/01-tactical-view.png`.
- **Sprite:** tactical view; `tile_block` canvas 128 × 80 px; anchor top-face diamond center (64, 32); layer `floor`. The top face fills the canvas width edge to edge with no padding so neighbouring tiles touch, and the side faces fill the 16 px below it. Route paw trail and rubble are separate variants so the engine can swap them.
- **Animations:** Static. Variants: `floor_empty.png`, `floor_hover.png`, `floor_invalid.png`, `floor_route.png`, `floor_rubble.png`, plus one covering per floor look: `floor_carpet.png` (floor 1), `floor_boards.png` (floor 2), `floor_rug.png` (floor 3), `floor_tiles.png` (floor 4), `floor_sisal_mat.png` (floor 5).
- **Prompt:**

  ```text
  A single chunky raised square block of plush carpet, a deep fuzzy shag pile with visible soft individual fibres and a velvety fluffy surface that catches the light, fuzzy fibres spilling softly over rounded pillowy edges, a short visible side thickness on the two front faces. A plain neutral light warm-grey with no colour cast, evenly lit so it can be tinted to any colour later. One tile only, the diamond top exactly twice as wide as it is tall, no ground plane, no cast shadow. View: tactical
  ```

### Floor plate (`floor_plate`)

- **Name:** Floor plate / Placa etajului
- **Role:** Under the lane rules (V1), one painted image of a whole floor: a thin carpeted deck on sisal legs with a rope fence, standing in the living room, its 12 × 10 grid painted with the layout's lanes, pads and 2x2 station lots. The floor view and the battle are the same scene drawn on it: the floor view frames the whole plate with the stations open, the battle camera frames the grid with the stations shut, as they also are in the floor view while a wave is under way. The simulation reads only the layout's text map, never the plate.
- **Silhouette:** A carpeted deck seen in the tactical 2:1 dimetric view, its top a grid of felt patches: cream lanes from the entrance to the Nap Spot, round green cushion pads beside them, cream stitched squares for lots, the level's felt elsewhere; rope posts with lanterns on the rim. Each level is one tier of the same cat tree in the same living room (window and paw-print curtains upper left, bookshelf right, sofa left), seen from lower down at each level: levels 1 to 4 stand on thick sisal-wrapped posts with plush staggered tiers below, with one signature piece each (level 1 a cubby, hammock and perches, level 2 a hammock and pompom, level 3 a cat-ear cubby, level 4 a scratching ramp up to the deck on the base board); level 5 is the base board lying on the floor.
- **Colors and materials:** felt in each level's own colour (tuning defaults in `tools/plate_bake.py`: level 1 lilac, level 2 the painted pink `carpet_mauve`, level 3 sage, level 4 deep dusty rose, level 5 plum shadow), cream lanes and lots (`cream`), green pads (`leaf`), `sisal` posts and rope, carpet and floorboards, warm window light from the upper left, full sun at level 1 to lamp-lit shade at level 5 (the deck is graded to its level's light, `LIGHT` in `tools/plate_bake.py`).
- **States to show:** One image per layout, its felt in its level's colour, set in its level's room. The floor view shows it whole with the buildings lit; the battle camera, and the floor view while a wave is under way, show the buildings shut. Every layout has its own plate (15 painted from guide images on the deck grid, `just plate-verify` checks that lanes, pads, lots and anchors sit where the layout puts them); a layout without one would use the fallback `deck_3` plate, and the game draws the layout's lanes, pads and lots over the deck's grid in this palette (lanes cream, pads green cushions, lots stitched cream squares, the entrance orange, the Nap Spot yellow). Picking an item lights the cells it can go on: pads for a weapon, lanes for a trap or barricade, free lots for a station.
- **Facing:** None.
- **Concept image:** `art/plates/deck_3.webp` (the fallback) and `visual-references/01-tactical-view.png`.
- **Sprite:** tactical view; `plate` canvas 1792 × 1152 px at 1 plate pixel per board pixel; pinned by an affine fit of three grid corners listed per plate in `game/view/floor_plate.gd` (`GRIDS`; for `deck_3` the top, right and left corners are (800, 150), (1568, 534) and (160, 470)); layer `floor`, under the board. The blurred, darkened copy behind it and the haze over the board were removed in PR 226, so the plate and room are drawn crisp; the plate's own edges are still feathered by 14 percent in `floor_tiles.gd`. On a phone the room is left out and the plate sits on a plain warm ground (PR 227). Files: `art/plates/<layout_id>.webp`, falling back to `art/plates/deck_3.webp`. They are baked by `just plate-bake` from the painted masters in `art/plate_masters/` (the same names, all in pink felt): a layout of tier N gets level N's felt colour, with its pile, light and shade kept and every lane, pad, lot and anchor left as painted, and its deck is set into level N's room, `art/plate_masters/rooms/room_L<N>.webp` (painted around the `deck_3` deck on the same grid, so the deck is pasted back exact). `deck_3` keeps its own room.
- **Animations:** Static. Variants: `deck_3.webp` (fallback), then one `<layout_id>.webp` per layout of `definitions/layouts.gd`.
- **Prompt:**

  ```text
  A cozy miniature cat-tree deck in a warm living room, seen from a fixed 2:1 dimetric isometric camera: a thin rectangular platform of soft pink felt on short sisal-rope legs, a rope fence on wooden posts with small lanterns around its rim. Its top is a 12 by 10 grid of felt patches: a cream felt path following the given lane map from an orange entrance patch to a yellow paw-print Nap Spot patch, round green cushion pads beside the path, cream stitched squares two cells wide for buildings, pink felt elsewhere. Around it a warm wooden floor, a sunny window with paw-print curtains on the left, a small cat tree and a bookshelf behind, a yarn basket in front right. Golden late-afternoon light from the upper left, soft clay-toy rendering. No characters, no buildings, no text. View: tactical
  ```

- **Room prompt** (one per level, an edit of `deck_3` with `visual-references/02-tower-overview.png` as the tree and the level 1 room as the support reference; the bake pastes the real deck back):

  ```text
  Edit image 1. Keep the deck's top surface, carpet, paths, cushions, stitched squares, fence, posts and lanterns exactly where and how they are, same camera, same frame. Repaint everything else in the same plush miniature clay-toy style, golden hour. The deck is one tier of the cat tree in image 2, built into it: thick round posts wrapped in natural sisal rope, plush dusty-pink platform edges, staggered tiers; only real store-bought cat-tree parts; every post connects to another tier or the floor; nothing rises above the deck. The room is image 2's room: window and paw-print curtains upper left, sofa left, bookshelf and a cat-face lamp right. Lower tiers get less sun and more warm lamp light, never night. No cats, no characters, no text.
  Level 1, top: camera near the ceiling, upper window and sun, posts dropping steeply past a cubby, a hammock, perches and a pompom to tiers and the floor far below.
  Level 2: one long plush hammock between the front posts and a pompom; the middle of the window, the top shelves.
  Level 3: one large cat-ear cubby on the tier under the front left; the window sill and the sofa back, the cat-face lamp.
  Level 4: short posts on the base board, a sisal scratching ramp up to the deck's front left; the sofa seat, the bottom shelves.
  Level 5, bottom: the deck is the thick base board on the carpet with a soft contact shadow, a cubby beside it, a toy mouse and yarn; the sofa legs; no window or sun patches, the shadiest level.
  ```

### Perimeter and unbuildable cells (`perimeter`)

- **Name:** Perimeter / Margine
- **Role:** The outer ring of every floor, plus a ragged one or two columns along the left and right sides, cannot be built on. Mobs can still walk through the open ones, so the perimeter frames the board without hiding the routes.
- **Silhouette:** Edge tiles drawn as baseboards and skirting along the walls, with uneven inner corners where the margin is two cells deep.
- **Colors and materials:** Darker varnished wood, a painted baseboard strip, scuffs, a lost button or bottle cap. Slightly desaturated so buildable cells pop.
- **States to show:** Plain, hover (a small "no build" paw icon), and the doorway and window cutouts described below.
- **Facing:** None.
- **Concept image:** `visual-references/01-tactical-view.png`.
- **Sprite:** tactical view; `tile` canvas 128 × 64 px; anchor diamond center (64, 32); layer `floor`. Baseboard strip drawn along the outer edge of the diamond, no more than 20 px tall so it stays inside the canvas.
- **Animations:** Static. Variants: `perimeter_plain.png`, `perimeter_corner.png`, `perimeter_hover.png`, `perimeter_doorway.png`, `perimeter_window.png`, plus `perimeter_trim_alt.png` and `perimeter_corner_trim_alt.png` (a painted `rose` skirting instead of cream, for Endurance floors 6 to 10).
- **Prompt:**

  ```text
  A single diamond edge tile of a living room floor: dark varnished wood planks with a painted cream baseboard strip along the back edge, slightly desaturated. A few small scuffs, a lost red button and a tiny bottle cap resting on the planks. Chunky toy diorama piece with a soft darker rim. Palette wood #9A6440, cream #F6E7D0, muted beige. View: tactical
  ```

### Entrance (`entrance`)

- **Name:** Entrance / Intrare
- **Role:** Where ground mobs come in, always on the floor's left edge. The first floor has one main entrance in the middle row; the second floor adds a second entrance above it and the third floor a third below. Raccoons, shielded raccoons and squirrels can use any entrance; most others use the main one. Chonkinator and the Vacuum also arrive through a seeded entrance. Every arrival refreshes the glow. A group entering through one door shares a puff of stuffing until a half-second gap between arrivals.
- **Silhouette:** A gap in the skirting about one tile tall: a cat flap, a half-open door, or a mouse hole, one per entrance so they are easy to tell apart.
- **Colors and materials:** Painted door wood, a brass cat flap, a shadowy arch with a draught.
- **States to show:** Quiet, next spawn warning (flap twitches, a small arrow with the next mob's silhouette), active spawn (flap swings), raid group arriving (several silhouettes queued behind the flap), and the Lookout's scouting marker when intel names the entrance.
- **Facing:** Opens toward the floor (east).
- **Concept image:** `visual-references/01-tactical-view.png`.
- **Sprite:** tactical view; `tile_tall` canvas 128 × 128 px; anchor diamond center of the footprint (64, 96); layer `structure`. Three designs, one per entrance: `entrance_flap` (main), `entrance_door` (second floor), `entrance_hole` (third floor). The spawn arrow and queued silhouettes are overlays. Until these exist, the board draws the pilot's cat-ear arch (`entrance_arch`) 1.2 tiles wide and tall on each entrance, so the pads beside it stay in view.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Quiet | 4 | 8 | loop | SE |
  | Next spawn warning (flap twitches) | 4 | 8 | loop | SE |
  | Active spawn (flap swings) | 6 | 12 | once | SE |
  | Raid group queued behind the flap | 6 | 12 | loop | SE |
  | Spawn arrow with mob silhouette (overlay) | 4 | 8 | loop | SE |
  | Lookout scouting marker (overlay) | 4 | 8 | loop | SE |

  Single facing (SE, into the floor from the left edge), no mirroring.
- **Prompt:**

  ```text
  A small cat flap set into a painted baseboard wall segment: a brass framed swinging flap panel, slightly ajar, with a dark shadowy gap behind it and a faint draught curl. Painted warm wood door surround, a tiny scratched step in front. Chunky toy diorama piece, about one tile wide and a little taller. Palette wood #9A6440, mustard #E3B341 brass, cream #F6E7D0. View: tactical
  ```

### Window entry (`window`)

- **Name:** Window / Fereastră
- **Role:** A cell on the floor's top or bottom edge, left of the Nap Spot's column, where a dust moth squeezes in. Picked per spawn, so any of those edge cells can light up.
- **Silhouette:** A small window frame set into the edge, one tile wide, with a gap at the sash.
- **Colors and materials:** White painted frame, a lace curtain, a sliver of daylight through the gap.
- **States to show:** Closed and quiet, warning (curtain stirs), moth entry (sash lifts a crack, dust puffs in), and a faint straight dotted line from the window to the Nap Spot showing the flyer's path.
- **Facing:** Faces into the floor from the top or bottom edge.
- **Concept image:** none.
- **Sprite:** tactical view; `tile_tall` canvas 128 × 128 px; anchor diamond center of the footprint (64, 96); layer `structure`. Placed on the top edge (faces SW) or the bottom edge (faces NE). The dotted flight line is a separate `ground_fx` overlay.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Closed and quiet | 4 | 8 | loop | SE, NE (mirrored) |
  | Warning (curtain stirs) | 4 | 8 | loop | SE, NE (mirrored) |
  | Moth entry (sash lifts, dust puffs in) | 6 | 12 | once | SE, NE (mirrored) |
  | Flight path dotted line (overlay) | 4 | 8 | loop | SE, NE (mirrored) |
- **Prompt:**

  ```text
  A small white painted window frame set into a wall edge, two glass panes, the sash raised a thin crack, a sliver of warm daylight spilling through. A short lace curtain in cream gathered at one side, a tiny wooden sill. Chunky toy diorama piece, rounded corners, one tile wide. Palette cream #F6E7D0, sky #8EC3DE glass, wood #9A6440 sill. View: tactical
  ```

### Nap Spot (`nap_spot`)

- **Name:** Nap Spot / Culcușul de somn
- **Role:** The goal of every floor, one tile in from the right edge in the middle row. Mobs that reach it cost comfort; squirrels steal fish there instead; crawlers settle in; Chonkinator occupies it; the Vacuum sucks at it. Nothing can be built on it.
- **Silhouette:** A round cat bed with a sleeping cat curled in it, about a tile, slightly raised.
- **Colors and materials:** Plush cream lining, a knitted rim, a tiny pillow, a fish stash bowl beside it. A soft glow under the bed scales with comfort.
- **States to show:** Cosy (full comfort, cat snoring, Zzz), restless (comfort dropping, cat stirs, ears flat), comfort hit (a puff and a sad ear flick on each arrival), robbed (fish bowl tipped), occupied by a crawler or by Chonkinator, being vacuumed (blanket and fur pulled toward the nozzle), comfort reset (bed fluffs up, sparkles), and failure (empty bed, cat gone).
- **Facing:** Front-on.
- **Concept image:** `visual-references/02-tower-overview.png`.
- **Sprite:** tactical view; `tile_tall` canvas 128 × 128 px; anchor diamond center of the footprint (64, 96); layer `structure`. Mobs that occupy it (crawler, Chonkinator) are drawn separately on the `unit` layer. The comfort glow is an overlay on `ground_fx`.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Cosy (cat snoring) | 6 | 8 | loop | Front-on (SE only) |
  | Restless (ears flat) | 6 | 8 | loop | Front-on (SE only) |
  | Comfort hit (puff, ear flick) | 3 | 12 | once | Front-on (SE only) |
  | Robbed (fish bowl tipped) | 4 | 8 | loop | Front-on (SE only) |
  | Occupied (cat hiding under the rim) | 4 | 8 | loop | Front-on (SE only) |
  | Being vacuumed (blanket and fur pulled) | 6 | 12 | loop | Front-on (SE only) |
  | Comfort reset (bed fluffs, sparkles) | 8 | 12 | once | Front-on (SE only) |
  | Failure (cat gone, empty bed) | 8 | 12 | once | Front-on (SE only) |
  | Comfort glow under the bed (overlay) | 6 | 12 | loop | Front-on (SE only) |
- **Prompt:**

  ```text
  A round plush cat bed with a thick knitted rim in cream, a tiny pillow, and a small orange cat curled asleep inside with tiny rising bubbles of sleep. A little fish stash bowl in mustard beside it. Soft warm glow under the bed. Chunky toy diorama piece, about one tile wide, slightly raised on a low base. Palette cream #F6E7D0, rose #E58FA8 rim, mustard #E3B341. View: tactical
  ```

### Exterior attachment slot (`slot`)

- **Name:** Station slot / Loc de stație
- **Role:** Spots on the outside of each floor where production stations attach. A floor has its level plus 3 slots, so 4 on the first floor. Commands address them as negative cells: slot 1 is cell −1, slot 2 is cell −2, and so on. Label each slot with its cell number. Chonkinator brushes past one seeded slot per floor during his climb. Under the lane rules a slot is a 2x2 lot on the [floor plate](#floor-plate-floor_plate) (lot n is cell −1 − n): its station stands on the lot as the pilot building `art/pilot/final/bld_<kind>.png`, open in the floor view between waves and shut (`bld_<kind>_shut.png`: each opening covered by a puffy honey-mustard felt blind quilted in stitched diamonds, pulled down outside the wall from a roll, lights out (dark windows, unlit lanterns, no smoke), the toy chest's own lid shut and strapped, the ranger lookout under a snug quilted cosy, no kitten, a little quieter in tone; the game also dims it to a cool dusk and nails two crossed stitched felt straps over its front, so a shut station reads at a glance) while a wave is under way or the battle camera shows the floor, and a tap on any of the lot's four cells addresses the slot.
- **Silhouette:** A sturdy bracket or shelf ledge bolted to the outside wall of the floor, wide enough for one station.
- **Colors and materials:** Unpainted plywood ledge, metal L-brackets, a few screws, a chalk outline where the station will sit.
- **States to show:** Empty (chalk outline and a "+"), occupied (station sitting on it), targeted by Chonkinator (warning paw print when intel shows his route), and damaged (bent bracket after a station there was destroyed).
- **Facing:** Faces outward from the tower wall.
- **Concept image:** `visual-references/02-tower-overview.png`.
- **Sprite:** tower view; `station` canvas 256 × 256 px; anchor bottom-center of the ledge (128, 240); layer `structure` (tower active layer, parallax 1.0×). The cell number label is drawn by the engine, not in the image.
- **Animations:** Static. Variants: `slot_empty.png`, `slot_occupied.png` (ledge only, the station sits on top as its own sprite), `slot_targeted.png`, `slot_damaged.png`.
- **Prompt:**

  ```text
  A sturdy unpainted plywood shelf ledge bolted to a wall by two metal L-brackets with a few round screws. A chalk outline of a small box drawn on the top with a chalk plus mark in the middle, slightly smudged. Light wood grain, tiny splinters at the edge. Chunky toy diorama piece, wide enough for one small machine. Palette sisal #D6B077, wood #9A6440, tin_grey #6F7480 brackets. View: tower
  ```

### Tower floor stack (`tower`)

- **Name** — Tower / Turn
- **Role** — Follow the descent from the sleeping perch to the rug. The top stop is floor 1. Selecting a reached floor shows its crew and station counts and opens that deck for management. A locked stop shows its unlock wave.
- **States to show** — Gold marks the selection. Reached floors have warm labels, unreached floors have muted labels. The summary distinguishes the live room from reclaimed ones. Longer campaigns page the map in groups of five.
- **Art** — `art/pilot/final/tower_map.png` (887 × 1774, transparent). The desktop view pairs the tree with the selected board or a misted deck and mouse. The portrait view keeps the tree, labels and visit button. The client draws floor numbers and controls.
- **Prompt** — A tall freestanding cat tree seen slightly from above, five distinct upholstered platforms linked by thick sisal posts. Leave the stops easy to pick out against a warm living room. Show the top bed and the base. Transparent surround, no labels.
- **Reference** — `visual-references/02-tower-overview.png`.

### Floor choice card (`floor_choice`)

- **Name** — Floor layout / Etaj propus
- **Role** — Compare the three rooms below the secured floor. Each card shows the layout, bed, trait or Standard, station slots, pads and path length from each entrance. Gold rings and the by-bed count mark starting pads within Cannon range of the bed. A zero tints that line coral.
- **States to show** — Resting and highlighted felt cards with a gold Choose room button. Route comparison tags identify longer and shorter approaches when they differ.
- **Art** — `BoardView` draws a preview from each offered layout, beside the text on phones and above it on desktop. Keep the labels and whole-card hit area in the client.

### Floor trait (`floor_trait`)

- **Name:** Floor trait / Trăsătura etajului (Cozy / Călduros, Drafty / Cu curent, Cluttered / Aglomerat, Sunny / Însorit, Quiet / Liniștit)
- **Role:** A passive bonus of one floor, rolled when the floor is offered (floor choice), kept by the chosen floor for the rest of the run and active while that floor is the battlefield. It is shown as a badge on the floor choice card and on the active floor, with a sentence saying what it does. Cozy: weapons on the floor have more accuracy. Drafty: mobs move faster and each repelled mob pays a fish more. Cluttered: wrappers slow mobs more and walls cost a fish more to place. Sunny: rookie crews deal more damage. Quiet: mobs injure crews less often. A floor can also have no trait.
- **Silhouette:** Two parts. A round sticker badge (an `icon`, shown about 28 px across) (one icon per trait: a rolled rug, a pair of blowing curtains, a stack of boxes, a sun patch, a sleeping cushion with "z"), and an ambient tint over the floor's tiles at 12 percent opacity that never hides tile edges or the path.
- **Colors and materials:** Cozy: a small braided `rose` and `cream` rug lying in a corner, tint warm `rose`. Drafty: pale `sky` curtains billowing from a window cell, tint cool `sky`. Cluttered: a heap of taped `cardboard` boxes and a yarn ball in a corner, tint dusty `cardboard`. Sunny: soft `mustard` and `cream` light patches on the carpet, tint `mustard`. Quiet: two sleeping cushions in `carpet_lavender` with small "z" marks, tint `carpet_lavender`. The badge is `cream` paper with an `ink` contact edge.
- **States to show:** Badge idle, badge hovered (a tooltip with the trait's sentence), floor active (ambient animation plays), floor dormant (ambient frozen and desaturated), no trait (no badge, no tint).
- **Facing:** Badge front-on; ambient props follow the board's isometric angle and sit on the floor's corner tiles, away from the path.
- **Concept image:** none.
- **Sprite:** Badge: UI; `icon` canvas 64 × 64 px (shown at about 28 px); anchor center (32, 32); layer `ui`. Ambient prop: tactical view; `tile_tall` canvas 128 × 128 px; anchor (64, 96); layer `structure`, on a corner tile away from the path. Tint: a full-floor overlay on layer `ground_fx`, `multiply` blend, drawn as a flat color with no sprite.
- **Animations:**

  Static badge variants: `floor_trait_badge_cozy.png`, `floor_trait_badge_drafty.png`, `floor_trait_badge_cluttered.png`, `floor_trait_badge_sunny.png`, `floor_trait_badge_quiet.png`. The hovered tooltip uses the interface kit; the dormant ambient is the active sheet's first frame, desaturated by the engine. Animated rows:

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Badge idle (one per trait, see the variants above) | 1 | 0 | static | Front-on (single view) |
  | Cozy ambient (rug corners lift in a slow breath) | 4 | 4 | loop | 4 isometric directions |
  | Drafty ambient (curtains blow, dust motes drift across) | 6 | 8 | loop | 4 isometric directions |
  | Cluttered ambient (a box tilts and settles) | 4 | 4 | loop | 4 isometric directions |
  | Sunny ambient (light patches creep across the carpet) | 6 | 4 | loop | 4 isometric directions |
  | Quiet ambient (cushions rise and fall, "z" floats up) | 6 | 4 | loop | 4 isometric directions |
- **Prompt:**

  ```text
  A set of five small badge icons on round cream paper stickers with a dark plum contact edge, each a chunky miniature household object: a braided rose and cream rug rolled at the ends, a pair of pale blue curtains blowing sideways, a stack of three taped cardboard boxes, a patch of warm yellow sunlight with a window cross on a lavender carpet, and a lavender cushion with a sleeping curl and a tiny z. Soft pre-rendered clay look, one warm key light from the upper left. Palette rose #E58FA8, cream #F6E7D0, sky #8EC3DE, cardboard #C99A62, mustard #E3B341, carpet_lavender #B79AC8, ink #4A3346. View: UI
  ```

## Kittens

### Crew kitten (`kitten`)

- **Name:** Kitten / Pisoi
- **Role:** Mans a cannon, sling or ballista. Rookies fire faster; veterans (12 XP) hit harder and target shielded raccoons first. Specialists start as veterans.
- **Silhouette:** Small cat, about half a tile, seated behind or on its weapon.
- **Colors and materials:** Varied coat colors; a small badge or collar marks rank (rookie plain, veteran star, specialist ribbon).
- **States to show:**
  - Idle at weapon, aiming, firing.
  - **Displaced:** when a boss destroys its weapon, the kitten tumbles clear unhurt (a short startled hop, fur puffed, no bandage) and walks back to the available crew pool.
  - **Injured:** bandaged paw or head, limping, shown resting in the pool or the Infirmary until it recovers. Injury comes from combat, not from structural destruction: a mob passing next to the weapon swipes at the crew (show a quick swipe cue from the mob and a yelp from the kitten). Tougher mobs injure more often. A healthy spare kitten then runs in to take the empty seat.
  - Recovered: bandage comes off with a stretch.
- **Facing:** Four directions (SE, SW, NE, NW; SE and NE drawn, others mirrored) while walking; when seated at a weapon it faces its target (SE or NE drawn, mirrored for SW and NW).
- **Concept image:** `visual-references/04-carpenter-hammering.png` for the cat style.
- **Sprite:** tactical view; `unit` canvas 128 × 128 px; anchor (64, 112); layer `unit`. The shadow ellipse is a separate `ground_fx` layer. At a weapon the kitten is drawn on its own `unit` layer over the weapon's `structure` layer.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Idle at weapon | 6 | 8 | loop | SE, NE (mirrored) |
  | Aiming | 4 | 12 | once, hold last frame | SE, NE (mirrored) |
  | Firing | 6 | 12 | once | SE, NE (mirrored) |
  | Walk (to the pool or to a seat) | 8 | 12 | loop | SE, NE (mirrored) |
  | Displaced (startled hop, fur puffed) | 8 | 12 | once | SE, NE (mirrored) |
  | Injured, limping walk | 8 | 12 | loop | SE, NE (mirrored) |
  | Yelp when swiped | 3 | 12 | once | SE, NE (mirrored) |
  | Resting while injured | 6 | 8 | loop | SE, NE (mirrored) |
  | Recovered (bandage off, stretch) | 8 | 12 | once | SE, NE (mirrored) |
  | Bandage (overlay) | 6 | 12 | loop | SE, NE (mirrored) |
  | Covered ears (Vacuum roar, at the weapon) | 6 | 8 | loop | SE, NE (mirrored) |
- **Prompt:**

  ```text
  A small chibi kitten with a big round head, huge shiny eyes, short stubby limbs and a fluffy upright tail, sitting alert on its haunches with front paws raised as if gripping a handle. Soft felt-like ginger and cream coat with tiny stripes, small pink ear insides, a plain collar with a little bell. About half a tile tall, rounded and cuddly. Palette cream #F6E7D0, mustard #E3B341, rose #E58FA8. View: tactical
  ```

### Rookie kitten (`kitten`, rookie)

- **Name:** Rookie kitten / Pisoi începător
- **Role:** Every recruit from the starting crew and the Kitten Academy. Fires faster than a veteran but hits for less, is less accurate, and loses 5 damage against shielded raccoons. Earns 1 XP for each mob its weapon repels.
- **Silhouette:** The crew kitten base, slightly smaller and rounder, oversized ears and paws.
- **Colors and materials:** Plain collar with no badge, fluffy kitten coat, wide eyes.
- **States to show:** Eager aiming (tail swishing), quick firing with a little recoil wobble, a missed shot (startled blink), XP gained (a tiny spark rising), promotion (the star badge pops on at 12 XP).
- **Facing:** As the crew kitten.
- **Concept image:** `visual-references/04-carpenter-hammering.png` for the cat style.
- **Sprite:** tactical view; `unit` canvas 128 × 128 px; anchor (64, 112); layer `unit`. The shadow ellipse is a separate `ground_fx` layer. At a weapon the kitten is drawn on its own `unit` layer over the weapon's `structure` layer. The rank badge is an overlay, so rookie is the base sheet with no badge.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Eager aiming (tail swishing) | 6 | 8 | loop | SE, NE (mirrored) |
  | Quick firing with recoil wobble | 6 | 12 | once | SE, NE (mirrored) |
  | Missed shot (startled blink) | 3 | 12 | once | SE, NE (mirrored) |
  | XP gained spark (overlay) | 6 | 12 | once | SE, NE (mirrored) |
  | Promotion (star pops on) | 10 | 12 | once | SE, NE (mirrored) |
- **Prompt:**

  ```text
  A very young chibi kitten, slightly smaller and rounder than usual, with oversized ears and big pillowy paws, wide sparkly eyes and fluffy fuzzy fur, sitting up eagerly with its tail curled to one side. A plain simple collar with no badge. Soft felt-like cream and light tabby coat, tiny pink nose. About half a tile tall. Palette cream #F6E7D0, rose #E58FA8, sisal #D6B077. View: tactical
  ```

### Veteran kitten (`kitten`, veteran)

- **Name:** Veteran kitten / Pisoi veteran
- **Role:** A kitten with 12 or more XP. Fires a little slower but hits harder and more accurately, ignores the shield penalty and targets shielded raccoons first.
- **Silhouette:** The crew kitten base, a bit lankier, steady posture, one ear notched.
- **Colors and materials:** Star badge on the collar, a small scar or a bandana, calmer half-lidded eyes.
- **States to show:** Steady aiming (still tail), firing with a firm stance, picking out a shielded raccoon (a brief target mark over it), hit.
- **Facing:** As the crew kitten.
- **Concept image:** `visual-references/04-carpenter-hammering.png`.
- **Sprite:** tactical view; `unit` canvas 128 × 128 px; anchor (64, 112); layer `unit`. The shadow ellipse is a separate `ground_fx` layer. At a weapon the kitten is drawn on its own `unit` layer over the weapon's `structure` layer. The star badge on the collar is an overlay (`kitten_badge_star_<state>_se-ne.png`).
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Steady aiming (still tail) | 6 | 8 | loop | SE, NE (mirrored) |
  | Firing with a firm stance | 6 | 12 | once | SE, NE (mirrored) |
  | Target mark over a shielded raccoon (overlay) | 4 | 8 | loop | SE, NE (mirrored) |
  | Hit | 3 | 12 | once | SE, NE (mirrored) |
  | Star badge (overlay) | 6 | 12 | loop | SE, NE (mirrored) |
- **Prompt:**

  ```text
  A grown chibi cat, a bit lankier than a kitten, sitting steady and upright with a calm half-lidded gaze, one ear with a small notch and a little blue bandana. A small gold star badge on the collar. Soft felt-like brown and cream coat, relaxed straight tail. About half a tile tall. Palette cardboard #C99A62, cream #F6E7D0, mustard #E3B341. View: tactical
  ```

### Specialist kitten (`kitten`, specialist)

- **Name:** Specialist kitten / Pisoi specialist
- **Role:** Joins at the first treat milestone, and after the final victory where no boss specialist takes its place (the legacy v0.1 campaign). Starts as a veteran with full veteran skills. A level-3 Kitten Academy also trains copies of the boss specialists already won this run (every third recruit); they look the same as the original specialist and carry the same trick, plus a small diploma badge.
- **Silhouette:** The crew kitten base with a distinct accessory: a tool belt, goggles pushed up on the head, or a little cap.
- **Colors and materials:** Ribbon on the collar in the treat milestone's red, brass goggles or a leather belt.
- **States to show:** Arrival (hops out of the treat jar, strolls in after the finale, or hops out of the Academy with a diploma), as the veteran states otherwise.
- **Facing:** As the crew kitten.
- **Concept image:** `visual-references/03-carpenter-atlas.png` for accessory and pose variety.
- **Sprite:** tactical view; `unit` canvas 128 × 128 px; anchor (64, 112); layer `unit`. The shadow ellipse is a separate `ground_fx` layer. At a weapon the kitten is drawn on its own `unit` layer over the weapon's `structure` layer. Specialist accessories are overlays on the veteran sheets (`kitten_acc_<id>_<state>_se-ne.png`), not separate full sheets. Other states reuse the veteran sheets. The ribbon on the collar is an overlay. An Academy-trained copy uses the same sheets and accessory overlay as its original specialist, with one extra overlay, a small diploma badge on the collar (`kitten_acc_diploma_<state>_se-ne.png`).
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Arrival (hops out of the treat jar, or strolls in) | 8 | 12 | once | SE, NE (mirrored) |
  | Ribbon (overlay) | 6 | 12 | loop | SE, NE (mirrored) |
  | Accessory per specialist (overlay) | 6 | 12 | loop | SE, NE (mirrored) |
  | Diploma badge (overlay, Academy-trained copies only) | 6 | 12 | loop | SE, NE (mirrored) |
- **Prompt:**

  ```text
  A chibi cat with a confident pose, standing proudly with paws on its hips, wearing small brass goggles pushed up on its head, a leather tool belt with a few tiny tools and a ribbon bow on the collar. Soft felt-like warm grey-brown coat with cream chest, big bright eyes. About half a tile tall. Palette yarn_red #D2424F ribbon, mustard #E3B341 brass, wood #9A6440 leather. View: tactical
  ```

#### Heavyweight (`kitten`, specialist `heavyweight`)

- **Name:** Heavyweight / Greul Categoriei
- **Role:** Joins when Chonkinator is beaten (the V0 finale, the V1 wave-10 milestone and the endurance finale). Starts as a veteran. Each hit of the weapon it crews knocks the target back one tile along its path. Bosses are too heavy to budge.
- **Silhouette:** A stocky, round crew kitten, a little wider than the others, with a wrestler's belt and a sweatband.
- **Colors and materials:** A gold championship belt with a tiny Chonkinator paw on the buckle, a red sweatband.
- **States to show:** Arrival (strolls in past the exhausted Chonkinator, flexing), a shove on each hit (the weapon recoils hard and the struck mob skids one tile back with dust puffs), otherwise as the veteran.
- **Facing:** As the crew kitten.
- **Concept image:** `visual-references/03-carpenter-atlas.png` for accessory and pose variety.
- **Sprite:** tactical view; `unit` canvas 128 × 128 px; anchor (64, 112); layer `unit`. The shadow ellipse is a separate `ground_fx` layer. At a weapon the kitten is drawn on its own `unit` layer over the weapon's `structure` layer. Specialist accessories are overlays on the veteran sheets (`kitten_acc_<id>_<state>_se-ne.png`), not separate full sheets. Other states reuse the veteran sheets.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Arrival (strolls in, flexing) | 8 | 12 | loop | SE, NE (mirrored) |
  | Shove on each hit (weapon recoils hard) | 6 | 12 | once | SE, NE (mirrored) |
  | Mob skid dust puffs (overlay, `fx` layer) | 6 | 12 | once | SE, NE (mirrored) |
  | Belt and sweatband (overlay) | 6 | 12 | loop | SE, NE (mirrored) |
- **Prompt:**

  ```text
  A stocky round chibi cat, wider than a normal kitten, standing with a proud flexing pose, arms bent. A big shiny gold championship belt with a small paw shape on the buckle around its middle and a red sweatband on its forehead. Soft felt-like grey-brown and cream coat, determined grin, tiny fluffy tail. About half a tile tall. Palette mustard #E3B341, yarn_red #D2424F, cream #F6E7D0. View: tactical
  ```

#### Dust Buster (`kitten`, specialist `dust_buster`)

- **Name:** Dust Buster / Vânătorul de Praf
- **Role:** Joins when the Great Dustball challenge is won, next to its fish reward (V1). Starts as a veteran. Each hit of the weapon it crews also bursts on the ground around the target, dealing half the hit's damage (at least 1) to every other walking or crawling enemy within one tile. Flyers are spared.
- **Silhouette:** The crew kitten base with a feather duster slung on its back and a dust mask pulled down around its neck.
- **Colors and materials:** Grey-blue overalls, a pastel feather duster, a white cotton mask.
- **States to show:** Arrival (hops out of the settling dust cloud of the defeated Dustball), a dust burst ring on the tiles around each struck mob, otherwise as the veteran.
- **Facing:** As the crew kitten.
- **Concept image:** `visual-references/03-carpenter-atlas.png` for accessory and pose variety.
- **Sprite:** tactical view; `unit` canvas 128 × 128 px; anchor (64, 112); layer `unit`. The shadow ellipse is a separate `ground_fx` layer. At a weapon the kitten is drawn on its own `unit` layer over the weapon's `structure` layer. Specialist accessories are overlays on the veteran sheets (`kitten_acc_<id>_<state>_se-ne.png`), not separate full sheets. Other states reuse the veteran sheets. The feather duster is slung on its back and drawn on the kitten's side, so this overlay is drawn in all four directions.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Arrival (hops out of the settling dust cloud) | 8 | 12 | once | SE, SW, NE, NW |
  | Dust burst ring on the tiles around a struck mob (overlay, `ground_fx` layer) | 6 | 12 | once | SE, NE (mirrored) |
  | Feather duster and mask (overlay) | 6 | 12 | loop | SE, SW, NE, NW |
- **Prompt:**

  ```text
  A chibi cat in small grey-blue overalls with a pastel feather duster slung across its back and a white cotton dust mask pulled down around its neck, standing cheerfully with one paw on the duster handle. Soft felt-like cream and light brown coat, bright round eyes, a few tiny dust specks around it. About half a tile tall. Palette sky #8EC3DE overalls, cream #F6E7D0, rose #E58FA8. View: tactical
  ```

#### Cord Cutter (`kitten`, specialist `cord_cutter`)

- **Name:** Cord Cutter / Tăietorul de Cablu
- **Role:** Joins when the Vacuum is unplugged (the V1 finale), in place of the generic final specialist. Starts as a veteran. The weapon it crews can target burrowed beetles and flyers, even a cannon.
- **Silhouette:** The crew kitten base with a coil of cut cord over one shoulder and small pliers on its belt.
- **Colors and materials:** The Vacuum's grey-and-red cord, yellow insulated pliers, a headlamp.
- **States to show:** Arrival (drags the unplugged cord off the top floor), aiming down at a burrowed beetle (headlamp beam on the dirt) and up at a flyer, otherwise as the veteran.
- **Facing:** As the crew kitten.
- **Concept image:** `visual-references/03-carpenter-atlas.png` for accessory and pose variety.
- **Sprite:** tactical view; `unit` canvas 128 × 128 px; anchor (64, 112); layer `unit`. The shadow ellipse is a separate `ground_fx` layer. At a weapon the kitten is drawn on its own `unit` layer over the weapon's `structure` layer. Specialist accessories are overlays on the veteran sheets (`kitten_acc_<id>_<state>_se-ne.png`), not separate full sheets. Other states reuse the veteran sheets. The cord coil sits on one shoulder, so its overlays are drawn in all four directions.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Arrival (drags the cord off the top floor) | 8 | 12 | loop | SE, SW, NE, NW |
  | Aiming down (headlamp beam on the dirt) | 4 | 12 | once, hold last frame | SE, SW, NE, NW |
  | Aiming up at a flyer | 4 | 12 | once, hold last frame | SE, SW, NE, NW |
  | Headlamp beam (overlay) | 6 | 12 | loop | SE, SW, NE, NW |
  | Cord coil, pliers and headlamp (overlay) | 6 | 12 | loop | SE, SW, NE, NW |
- **Prompt:**

  ```text
  A chibi cat with a coil of grey and red electrical cord over one shoulder, small yellow handled pliers hanging on its belt and a small headlamp strapped on its head with a soft warm beam. Standing ready with a determined look, soft felt-like black-and-white tuxedo coat, big bright eyes. About half a tile tall. Palette grey and red cord, yarn_red #D2424F, mustard #E3B341 pliers. View: tactical
  ```

### Kitten breeds (`breed`)
- **Name:** Breed / Rasă
- **Role:** In the current rules every regular recruit (the starting kittens and each Kitten Academy recruit) is born one of nine breeds, rolled from the run's seed, and keeps it. Specialists have no breed. A breed adds one small trait to the weapon or post its kitten crews. Inspect shows the breed and a short trait line; the legacy v0.1 campaign has no breeds.
- **Silhouette:** The crew kitten base. Breeds differ only by coat colours and markings, plus a slight size change for the Maine Coon.
- **Colors and materials:** Per breed, below.
- **States to show:** As the crew kitten, in the breed's coat. The rank badge or collar still shows rookie, veteran or specialist.
- **Facing:** As the crew kitten.
- **Sprite:** Palette and marking variants of the kitten rig; each entry below names its coat.
- **Animations:** Breeds are palette and marking variants of the kitten rig and reuse its animations; entries add only the cues they name.
- **Prompt:** See each breed.

#### Orange tabby (`orange`)

- **Name:** Orange tabby / Pisoi portocaliu
- **Role:** Chaotic: shoots wide (accuracy -10) but hits hard (damage +3).
- **Colors and materials:** Orange and cream tabby stripes on the forehead, back and tail, a pale muzzle and chest, rose nose.
- **States to show:** As the crew kitten, in this coat.
- **Facing:** As the crew kitten.
- **Sprite:** tactical view; `unit` canvas 128 × 128 px; anchor (64, 112); layer `unit`. A palette and marking variant of the crew kitten rig: it reuses the rookie and veteran sheets (`kitten_breed_<id>_<state>_se-ne.png` swaps only the coat colours and markings), never a new skeleton. Its coat: Orange and cream tabby stripes on the forehead, back and tail, a pale muzzle and chest, rose nose.
- **Animations:** Breeds are palette and marking variants of the kitten rig, so they play the same idle, aiming, firing, walk and injury animations as the crew kitten at the same frame counts and frame rates. A wild-eyed, slightly ruffled look marks its chaos.
- **Prompt:**

  ```text
  A chibi kitten with a bright orange coat and darker orange tabby stripes, a cream muzzle and chest, wide mischievous eyes and a ruffled tuft of fur, sitting alert on its haunches with front paws raised. Soft felt-like texture. About half a tile tall. Palette mustard #E3B341, cream #F6E7D0, rose #E58FA8. View: tactical
  ```

#### Bengal (`bengal`)

- **Name:** Bengal / Bengalez
- **Role:** Fast paws: fires 20% faster but each hit is 2 weaker.
- **Colors and materials:** Golden-tan coat with dark brown rosettes and spots, a white belly, a ringed tail with a dark tip.
- **States to show:** As the crew kitten, in this coat.
- **Facing:** As the crew kitten.
- **Sprite:** tactical view; `unit` canvas 128 × 128 px; anchor (64, 112); layer `unit`. A palette and marking variant of the crew kitten rig: it reuses the rookie and veteran sheets (`kitten_breed_<id>_<state>_se-ne.png` swaps only the coat colours and markings), never a new skeleton. Its coat: Golden-tan coat with dark brown rosettes and spots, a white belly, a ringed tail with a dark tip.
- **Animations:** Breeds are palette and marking variants of the kitten rig, so they play the same idle, aiming, firing, walk and injury animations as the crew kitten at the same frame counts and frame rates. Its ears twitch quicker in the aiming frames.
- **Prompt:**

  ```text
  A sleek chibi kitten with a golden-tan coat covered in dark brown rosette spots, a white belly, a ringed tail with a dark tip and big green-gold eyes, sitting alert on its haunches with front paws raised. Soft felt-like texture. About half a tile tall. Palette mustard #E3B341, wood #9A6440, cream #F6E7D0. View: tactical
  ```

#### Maine Coon (`maine_coon`)

- **Name:** Maine Coon / Maine Coon
- **Role:** Heavy hitter: damage +4, but fires 20% slower.
- **Colors and materials:** Long shaggy brown-and-grey tabby fur, a big ruff around the neck, tufted ears and a bushy tail; drawn a little larger than a normal kitten.
- **States to show:** As the crew kitten, in this coat.
- **Facing:** As the crew kitten.
- **Sprite:** tactical view; `unit` canvas 128 × 128 px; anchor (64, 112); layer `unit`. A palette and marking variant of the crew kitten rig: it reuses the rookie and veteran sheets (`kitten_breed_<id>_<state>_se-ne.png` swaps only the coat colours and markings), never a new skeleton. Its coat: Long shaggy brown-and-grey tabby fur, a big ruff around the neck, tufted ears and a bushy tail; drawn a little larger than a normal kitten.
- **Animations:** Breeds are palette and marking variants of the kitten rig, so they play the same idle, aiming, firing, walk and injury animations as the crew kitten at the same frame counts and frame rates. Its larger body sways slowly between shots.
- **Prompt:**

  ```text
  A large fluffy chibi kitten with long shaggy brown and grey tabby fur, a thick ruff around its neck, tufted ears and a very bushy tail, sitting alert on its haunches with front paws raised. Soft felt-like texture. About half a tile tall, a little wider than a normal kitten. Palette wood #9A6440, cream #F6E7D0, grey-brown. View: tactical
  ```

#### Siamese (`siamese`)

- **Name:** Siamese / Siamez
- **Role:** Piercing: each hit also strikes the next ground enemy behind the target.
- **Colors and materials:** Cream coat with dark seal-brown points on the ears, mask, paws and tail, and bright blue eyes.
- **States to show:** As the crew kitten, in this coat.
- **Facing:** As the crew kitten.
- **Sprite:** tactical view; `unit` canvas 128 × 128 px; anchor (64, 112); layer `unit`. A palette and marking variant of the crew kitten rig: it reuses the rookie and veteran sheets (`kitten_breed_<id>_<state>_se-ne.png` swaps only the coat colours and markings), never a new skeleton. Its coat: Cream coat with dark seal-brown points on the ears, mask, paws and tail, and bright blue eyes.
- **Animations:** Breeds are palette and marking variants of the kitten rig, so they play the same idle, aiming, firing, walk and injury animations as the crew kitten at the same frame counts and frame rates. A thin sonic ring (overlay, `fx` layer, 6 frames at 12 fps, once) trails behind the struck mob to the one behind it.
- **Prompt:**

  ```text
  A slender chibi kitten with a cream coat, dark seal-brown ears, face mask, paws and tail, and bright sky-blue eyes, sitting alert on its haunches with front paws raised. Soft felt-like texture. About half a tile tall. Palette cream #F6E7D0, seal brown, sky #8EC3DE. View: tactical
  ```

#### Tuxedo (`tuxedo`)

- **Name:** Tuxedo / Tuxedo
- **Role:** Commander: crewed weapons within one tile gain +5 accuracy.
- **Colors and materials:** Black coat with a white chest, belly, muzzle and paws, like a little dinner jacket; a tiny bow tie.
- **States to show:** As the crew kitten, in this coat.
- **Facing:** As the crew kitten.
- **Sprite:** tactical view; `unit` canvas 128 × 128 px; anchor (64, 112); layer `unit`. A palette and marking variant of the crew kitten rig: it reuses the rookie and veteran sheets (`kitten_breed_<id>_<state>_se-ne.png` swaps only the coat colours and markings), never a new skeleton. Its coat: Black coat with a white chest, belly, muzzle and paws, like a little dinner jacket; a tiny bow tie.
- **Animations:** Breeds are palette and marking variants of the kitten rig, so they play the same idle, aiming, firing, walk and injury animations as the crew kitten at the same frame counts and frame rates. A small pointing-paw overlay (4 frames at 12 fps, loop) shows its orders when it has neighbours.
- **Prompt:**

  ```text
  A chibi kitten with a glossy black coat, a white chest, muzzle and four white paws, and a tiny red bow tie, standing straight like a commander, sitting alert on its haunches with one front paw raised. Soft felt-like texture. About half a tile tall. Palette ink black, cream #F6E7D0, yarn_red #D2424F. View: tactical
  ```

#### Sleepy cat (`sleepy`)

- **Name:** Sleepy cat / Pisoi somnoros
- **Role:** Drowsy: fires half as often, but combat never injures it.
- **Colors and materials:** Soft grey-lavender coat with a paler belly, droopy half-closed eyes and a rumpled tuft on the head.
- **States to show:** As the crew kitten, in this coat.
- **Facing:** As the crew kitten.
- **Sprite:** tactical view; `unit` canvas 128 × 128 px; anchor (64, 112); layer `unit`. A palette and marking variant of the crew kitten rig: it reuses the rookie and veteran sheets (`kitten_breed_<id>_<state>_se-ne.png` swaps only the coat colours and markings), never a new skeleton. Its coat: Soft grey-lavender coat with a paler belly, droopy half-closed eyes and a rumpled tuft on the head.
- **Animations:** Breeds are palette and marking variants of the kitten rig, so they play the same idle, aiming, firing, walk and injury animations as the crew kitten at the same frame counts and frame rates. Its idle loop is a slow nodding doze; it never plays the injury or yelp states.
- **Prompt:**

  ```text
  A chubby chibi kitten with a soft grey-lavender coat, half-closed droopy eyes, a small yawn and a rumpled tuft of fur, sitting slumped on its haunches. Soft felt-like texture. About half a tile tall. Palette grey-lavender, cream #F6E7D0, rose #E58FA8. View: tactical
  ```

#### Ragdoll (`ragdoll`)

- **Name:** Ragdoll / Ragdoll
- **Role:** Soft landing: a cushion bouncer it crews holds 3 mobs instead of 2.
- **Colors and materials:** Cream coat with chocolate-brown points and a white blaze, white mittens on the front paws, and blue eyes; limp and relaxed pose.
- **States to show:** As the crew kitten, in this coat.
- **Facing:** As the crew kitten.
- **Sprite:** tactical view; `unit` canvas 128 × 128 px; anchor (64, 112); layer `unit`. A palette and marking variant of the crew kitten rig: it reuses the rookie and veteran sheets (`kitten_breed_<id>_<state>_se-ne.png` swaps only the coat colours and markings), never a new skeleton. Its coat: Cream coat with chocolate-brown points and a white blaze, white mittens on the front paws, and blue eyes; limp and relaxed pose.
- **Animations:** Breeds are palette and marking variants of the kitten rig, so they play the same idle, aiming, firing, walk and injury animations as the crew kitten at the same frame counts and frame rates. At a bouncer it flops over the cushion, which bulges for the third held mob.
- **Prompt:**

  ```text
  A fluffy chibi kitten with a cream coat, chocolate-brown ears and tail, a white blaze down the nose, white mittened front paws and sky-blue eyes, sitting relaxed and a little floppy on its haunches. Soft felt-like texture. About half a tile tall. Palette cream #F6E7D0, wood #9A6440, sky #8EC3DE. View: tactical
  ```

#### British Shorthair (`british_shorthair`)

- **Name:** British Shorthair / British Shorthair
- **Role:** Quick healer: recovers from injury in half the time (the Infirmary halves it again).
- **Colors and materials:** Dense, warm blue-grey coat with a soft lilac cast, clearly bluer and lighter than `dust_grey` and `tin_grey` so it never reads as an enemy, a round face with round copper eyes, a warm collar and a thick short tail.
- **States to show:** As the crew kitten, in this coat.
- **Facing:** As the crew kitten.
- **Sprite:** tactical view; `unit` canvas 128 × 128 px; anchor (64, 112); layer `unit`. A palette and marking variant of the crew kitten rig: it reuses the rookie and veteran sheets (`kitten_breed_<id>_<state>_se-ne.png` swaps only the coat colours and markings), never a new skeleton. Its coat: Dense, warm blue-grey coat with a soft lilac cast, a round face with round copper eyes and a thick short tail.
- **Animations:** Breeds are palette and marking variants of the kitten rig, so they play the same idle, aiming, firing, walk and injury animations as the crew kitten at the same frame counts and frame rates. Its resting-while-injured and recovered animations play at 1.5 times speed.
- **Prompt:**

  ```text
  A round chubby chibi kitten with a dense plush warm blue-grey coat with a soft lilac cast, a round face, round copper-orange eyes, a warm rose collar and a thick short tail, sitting alert on its haunches with front paws raised. Soft felt-like texture. About half a tile tall. Palette grey-blue, mustard #E3B341 eyes, cream #F6E7D0. View: tactical
  ```

#### Sphynx (`sphynx`)

- **Name:** Sphynx / Sphynx
- **Role:** Quick study: gains double experience from kills.
- **Colors and materials:** Bare pale-pink skin with faint wrinkles, a light peach fuzz on the nose and tail, huge ears, and a tiny knitted sweater.
- **States to show:** As the crew kitten, in this coat.
- **Facing:** As the crew kitten.
- **Sprite:** tactical view; `unit` canvas 128 × 128 px; anchor (64, 112); layer `unit`. A palette and marking variant of the crew kitten rig: it reuses the rookie and veteran sheets (`kitten_breed_<id>_<state>_se-ne.png` swaps only the coat colours and markings), never a new skeleton. Its coat: Bare pale-pink skin with faint wrinkles, a light peach fuzz on the nose and tail, huge ears, and a tiny knitted sweater.
- **Animations:** Breeds are palette and marking variants of the kitten rig, so they play the same idle, aiming, firing, walk and injury animations as the crew kitten at the same frame counts and frame rates. A small sparkle overlay (4 frames at 12 fps, once) pops on each kill's second experience point.
- **Prompt:**

  ```text
  A chibi kitten with smooth pale pink skin and faint wrinkles, huge pointed ears, big bright eyes, a thin tail and a tiny knitted sweater in a bright colour, sitting alert on its haunches with front paws raised. About half a tile tall. Palette rose #E58FA8, cream #F6E7D0, mustard #E3B341. View: tactical
  ```

### Kitten assignments (`kitten`, assigned)

- **Name:** Assigned kitten / Pisoi repartizat
- **Role:** A kitten in the available pool or seated at a cannon, sling, ballista or cushion bouncer. Unassigned weapons do nothing.
- **Silhouette:** The crew kitten base in each rank's look; seated poses fit inside the weapon's tile.
- **Colors and materials:** As each rank; a small floating crew number tag above the head for the text-to-art handoff.
- **States to show:** Available pool (kittens lounging on a cushion pile by the Conclave table), walking to a seat, seated at each weapon type (behind the cannon, on the sling's crossbar, perched on the ballista's stock), seated at the bouncer, resting in the Infirmary while injured.
- **Facing:** As the crew kitten.
- **Concept image:** `visual-references/04-carpenter-hammering.png`.
- **Sprite:** tactical view for seats, tower view for the pool; `unit` canvas 128 × 128 px; anchor (64, 112); layer `unit`. The shadow ellipse is a separate `ground_fx` layer. At a weapon the kitten is drawn on its own `unit` layer over the weapon's `structure` layer. Seats reuse the rank sheets with seated poses that fit inside the weapon's tile. The crew number tag is an overlay on the `ui` layer.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Available pool (lounging on a cushion pile) | 6 | 8 | loop | SE, NE (mirrored) |
  | Walking to a seat | 8 | 12 | loop | SE, NE (mirrored) |
  | Seated behind the cannon | 6 | 8 | loop | SE, NE (mirrored) |
  | Seated on the sling's crossbar | 6 | 8 | loop | SE, NE (mirrored) |
  | Perched on the ballista's stock | 6 | 8 | loop | SE, NE (mirrored) |
  | Seated at the bouncer | 6 | 8 | loop | SE, NE (mirrored) |
  | Resting in the Infirmary | 6 | 8 | loop | SE, NE (mirrored) |
  | Crew number tag (overlay) | 4 | 8 | loop | Front-on (single view) |
- **Prompt:**

  ```text
  A cheerful chibi kitten sitting upright in a small seated pose with both front paws held forward, tail curled around its side, wide curious eyes and a plain collar. Soft felt-like orange and cream coat. A small round tag floats above its head, blank and tinted rose. About half a tile tall, compact enough to fit inside one tile. Palette mustard #E3B341, cream #F6E7D0, rose #E58FA8. View: tactical
  ```

## Mobs

Each regular mob has one signature ability (standard, endurance and V1 rules; the legacy v0.1 rules have none). Ability numbers live in `definitions/combat.gd` and may be retuned; the briefs describe what the player must be able to read at a glance.

### Wind-up mouse (`mouse`)

- **Name:** Wind-up mouse / Șoricelul mecanic
- **Role:** Cheap, quick runner. **Wind-up sprint:** after every 4 tiles it dashes the next tile at triple speed. Slow and wrappers blunt the dash.
- **Silhouette:** Tin toy mouse with a big key in its back, rolling on small wheels as in `01-tactical-view.png`, under half a tile.
- **Colors and materials:** Grey painted tin, pink felt ears, brass key, visible rivets.
- **States to show:** Walking (key turning slowly), winding up (key spins fast, body crouches, a tick-tick cue) on the tile before the dash, sprinting (motion streaks, key a blur), hit, repelled (falls over, key stops).
- **Facing:** Four directions (SE, SW, NE, NW; SE and NE drawn, others mirrored).
- **Concept image:** `visual-references/02-tower-overview.png` for household scale.
- **Sprite:** tactical view; `small` canvas 96 × 96 px; anchor (48, 80), bottom-center, feet 16 px above the bottom edge; layer `unit`. Separate shadow ellipse layer (`ink` at 35 percent); the brass key is part of the body sprite.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Walk (key turning slowly) | 8 | 12 | loop | SE, NE (mirrored) |
  | Wind-up (crouch, key spins fast) | 4 | 12 | once | SE, NE (mirrored) |
  | Sprint (streaks, key a blur) | 6 | 12 | loop | SE, NE (mirrored) |
  | Hit | 3 | 12 | once | SE, NE (mirrored) |
  | Repelled (falls over, key stops) | 8 | 12 | once | SE, NE (mirrored) |
  | Slowed (overlay) | 6 | 12 | loop | SE, NE (mirrored) |
  | Held by bouncer (overlay) | 6 | 12 | loop | SE, NE (mirrored) |
- **Prompt:**

  ```text
  A chubby wind-up toy mouse, under half a tile tall, rolling on four small round wheels under its body instead of legs. Body of grey painted tin (tin_grey #6F7480) with visible rivets and soft scuffs, big round pink felt ears, tiny bead eyes, a long thin tail of bent wire. A large brass key (mustard #E3B341) sticks out of its back, caught mid-turn. Cheerful, mischievous face, snout slightly raised. View: tactical
  ```

### Dust bunny (`bunny`)

- **Name:** Dust bunny / Iepurașul de praf
- **Role:** Weakest, most numerous mob. **Split on defeat:** when repelled it bursts into 2 dust motes.
- **Silhouette:** Round fluffy dust ball with two droopy ear tufts, about a third of a tile.
- **Colors and materials:** Grey-beige fluff with lint, hair and a crumb or two stuck in it.
- **States to show:** Hopping walk, hit (fluff puffs out), defeated (bursts in a dusty pop that leaves two motes behind).
- **Facing:** Four directions (SE, SW, NE, NW; SE and NE drawn, others mirrored). The body is round, so only the ear tufts lean toward travel.
- **Concept image:** none.
- **Sprite:** tactical view; `small` canvas 96 × 96 px; anchor (48, 80), bottom-center; layer `unit`. Separate shadow ellipse layer. Dust motes it leaves behind are the `dust_mote` sprite.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Hop (hopping walk) | 8 | 12 | loop | SE, NE (mirrored) |
  | Hit | 3 | 12 | once | SE, NE (mirrored) |
  | Defeated (dusty pop) | 8 | 12 | once | SE, NE (mirrored) |
  | Slowed (overlay) | 6 | 12 | loop | SE, NE (mirrored) |
  | Held by bouncer (overlay) | 6 | 12 | loop | SE, NE (mirrored) |
- **Prompt:**

  ```text
  A round fluffy dust bunny about a third of a tile wide, mid-hop, a ball of grey-beige fluff (dust_grey #9C9AA6 blended with carpet_beige #E8CBA0) with two droopy ear tufts leaning forward. Strands of lint and long hair stick out, with one tiny crumb and a thread caught in the fluff. Two small dark bead eyes peek through the fuzz. Soft, slightly ragged edges, a cozy cute silhouette. View: tactical
  ```

### Dust mote (`dust_mote`)

- **Name:** Dust mote / Fărâmița de praf
- **Role:** Left behind when a dust bunny is repelled: 2 stamina, bunny speed, 2 comfort if it reaches the Nap Spot. Gives no kill, fish or XP.
- **Silhouette:** A tiny drifting speck of fluff, a quarter of a bunny, floating just above the floor.
- **Colors and materials:** Same grey-beige fluff as the bunny, slightly translucent.
- **States to show:** Drifting walk with a faint bob, hit (scatters into nothing).
- **Facing:** Front-on (S), single facing toward the camera, no mirroring.
- **Concept image:** none.
- **Sprite:** tactical view; `small` canvas 96 × 96 px; anchor (48, 80) on the ground, body drawn about 16 px higher so it floats just above the floor; layer `unit`. Separate shadow ellipse layer (smaller than the bunny's).
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Drift (faint bob) | 8 | 12 | loop | S (front-on) |
  | Hit | 3 | 12 | once | S (front-on) |
  | Repelled (scatters into nothing) | 8 | 12 | once | S (front-on) |
  | Slowed (overlay) | 6 | 12 | loop | S (front-on) |
- **Prompt:**

  ```text
  A tiny drifting speck of dust fluff, a quarter the size of a dust bunny, a soft translucent puffball in grey-beige (dust_grey #9C9AA6 with carpet_beige #E8CBA0 tint). Wispy strands curl out in all directions, with a few hair-thin fibres and one glinting pale fleck inside. No face. Light and airy, hovering slightly, with a gentle cel-shaded underside and a faint sparkle on the upper left. View: tactical
  ```

### Squirrel pickpocket (`squirrel`)

- **Name:** Squirrel pickpocket / Veverița hoață
- **Role:** First member of the Squirrel Syndicate thieves, from wave 6 (not in the legacy v0.1 rules). Quick, 14 stamina, sneaks in through any entrance. If it reaches the Nap Spot it takes no comfort but steals 4 fish (or what's left) and escapes.
- **Silhouette:** A lean red squirrel about half a tile, bushy tail held high, a tiny drawstring pouch over one shoulder.
- **Colors and materials:** Russet fur, cream belly, a black bandit mask and a striped flat cap marking the Syndicate; the pouch is patched burlap.
- **States to show:** Sneaking run (low, quick, tail flicking), hit, repelled (drops its cap), **stealing** (darts to the fish stash at the Nap Spot, stuffs fish into its pouch, a fish tail poking out) and escaping with the bulging pouch.
- **Facing:** Four directions (SE, SW, NE, NW; all four drawn because the pouch sits on one shoulder).
- **Concept image:** none.
- **Sprite:** tactical view; `unit` canvas 128 × 128 px; anchor (64, 112); layer `unit`. Separate shadow ellipse layer; the flat cap and pouch are part of the body sprite, and the stolen fish tail is a separate carried-item layer on the stealing and escape animations.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Walk (sneaking run, low and quick) | 8 | 12 | loop | SE, SW, NE, NW |
  | Hit | 3 | 12 | once | SE, SW, NE, NW |
  | Repelled (drops its cap) | 8 | 12 | once | SE, SW, NE, NW |
  | Steal (stuffs fish into pouch) | 8 | 12 | once | SE, SW, NE, NW |
  | Escape run (bulging pouch) | 6 | 12 | loop | SE, SW, NE, NW |
  | Slowed (overlay) | 6 | 12 | loop | SE, SW, NE, NW |
  | Held by bouncer (overlay) | 6 | 12 | loop | SE, SW, NE, NW |
- **Prompt:**

  ```text
  A lean red squirrel about half a tile tall, crouched in a sneaking run, bushy tail held high behind. Russet fur, cream belly, a black bandit mask over big bright eyes, and a striped flat cap in mustard #E3B341 and ink #4A3346. A small drawstring pouch of patched burlap hangs over one shoulder. Chibi proportions, big head, tiny clever paws, a sly grin. Warm grey-brown accents #7D6A5C on the tail tip. View: tactical
  ```

### Curtain gecko (`gecko`)

- **Name:** Curtain gecko / Șopârla de perdea
- **Role:** Climber, from wave 9 (not in the legacy v0.1 rules). Walks like other mobs but treats a wall as a slow tile instead of a dead end: crossing one takes 4× its usual time, and it picks whichever route is quicker for it. While on a wall it is an easy target. 14 stamina, 9 comfort if it arrives.
- **Silhouette:** A slim gecko about two thirds of a tile long, splayed sticky toes, curled tail.
- **Colors and materials:** Pale green with a faded floral pattern like old curtain fabric, big amber eyes.
- **States to show:** Walking (wriggling gait), **climbing** (clinging to the wall's face, slowly hauling itself up and over, toes gripping; the wall stays intact), dropping down the far side, hit, repelled (lets go and slides off).
- **Facing:** Four directions (SE, SW, NE, NW; SE and NE drawn, others mirrored). On a wall it faces up the wall (the NE and NW rows of the climb sheet).
- **Concept image:** none.
- **Sprite:** tactical view; `unit` canvas 128 × 128 px; anchor (64, 112); layer `unit`. Separate shadow ellipse layer, left on the floor while it climbs; the climbing animation is drawn against the wall's face and uses the same canvas.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Walk (wriggling gait) | 8 | 12 | loop | SE, NE (mirrored) |
  | Climb (hauling up and over the wall) | 8 | 12 | loop | SE, NE (mirrored) |
  | Drop (down the far side) | 6 | 12 | once | SE, NE (mirrored) |
  | Hit | 3 | 12 | once | SE, NE (mirrored) |
  | Repelled (lets go, slides off) | 8 | 12 | once | SE, NE (mirrored) |
  | Slowed (overlay) | 6 | 12 | loop | SE, NE (mirrored) |
- **Prompt:**

  ```text
  A slim gecko about two thirds of a tile long, caught mid-wriggle with splayed round sticky toe pads and a curled tail. Pale green skin (leaf #6E9F5B lightened) printed with a faded floral pattern like old curtain fabric, in cream #F6E7D0 and rose #E58FA8. Big amber eyes, a wide friendly mouth, soft belly. Chibi head about 40 percent of the body. Cloth-like texture with a tiny hem stitch along the tail. View: tactical
  ```

### Dust moth (`moth`)

- **Name:** Dust moth / Molia de praf
- **Role:** Flyer, from wave 5 (not in the legacy v0.1 rules). Enters through a window on the top or bottom edge of the floor and flies a straight line to the Nap Spot, over walls, wrappers, mines and lures. Only slings and ballistas can hit it; cannons can't. 8 stamina, fast, 5 comfort if it arrives.
- **Silhouette:** A plump fuzzy moth, about half a tile across with wings spread, always drawn above floor level with a soft shadow below.
- **Colors and materials:** Dusty beige and grey wings with faint eye spots, fluffy white body, feathery antennae.
- **States to show:** Squeezing in through a window gap (a window cue on the floor edge marks its entry), flying (fluttering wings, slight bobbing path), passing over a wall or trap (no reaction from the trap), hit by a sling stone or ballista bolt (puff of wing dust), repelled (spirals down). Cannon shots should visibly never aim at it.
- **Facing:** Eight directions while flying (SE, SW, NE, NW, S, N, E, W; SE, NE, E, S, N drawn, SW, NW, W mirrored), since its line runs diagonally across the grid.
- **Concept image:** none.
- **Sprite:** tactical view; `small` canvas 96 × 96 px; anchor (48, 80) on the ground with the body drawn 48 px higher; layer `air`. Separate soft ellipse shadow layer left on the floor under it; the window-gap entry cue is an `fx` sprite.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Window squeeze (entering) | 8 | 12 | once | SE, NE, E, S, N (SW, NW, W mirrored) |
  | Flight (fluttering, slight bob) | 6 | 12 | loop | SE, NE, E, S, N (SW, NW, W mirrored) |
  | Hit | 3 | 12 | once | SE, NE, E, S, N (SW, NW, W mirrored) |
  | Repelled (spirals down) | 8 | 12 | once | SE, NE, E, S, N (SW, NW, W mirrored) |
- **Prompt:**

  ```text
  A plump fuzzy dust moth with wings spread, about half a tile across, seen from slightly above. Dusty beige and grey wings (dust_grey #9C9AA6, carpet_beige #E8CBA0) with faint round eye spots and soft scalloped edges, a fluffy white body, big dark eyes and feathery comb antennae. Powdery scale texture, small stubby legs tucked under. Gentle, drifting and a little sleepy. View: tactical
  ```

### Raccoon (`raccoon`)

- **Name:** Raccoon / Ratonul
- **Role:** Sturdy, smart-routing thief. **Trap disarm:** the first mine or wrapper on its route is switched off for the rest of the wave, and the raccoon takes no effect from it.
- **Silhouette:** Hunched masked raccoon, close to a full tile, carrying a small sack.
- **Colors and materials:** Grey and black fur, black eye mask, striped tail, burlap sack.
- **States to show:** Walking, sniffing ahead, **disarming** (crouches over the trap and fiddles with tiny paws; the trap gets a red "off" tag or its wrapper is peeled back), hit, repelled.
- **Facing:** Four directions (SE, SW, NE, NW; all four drawn because the sack hangs on one side).
- **Concept image:** none.
- **Sprite:** tactical view; `unit` canvas 128 × 128 px; anchor (64, 112); layer `unit`. Separate shadow ellipse layer; the burlap sack is part of the body sprite. The red "off" tag on a disarmed trap is an `icon` overlay on that trap.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Walk | 8 | 12 | loop | SE, SW, NE, NW |
  | Sniff (nose to the air) | 6 | 8 | loop | SE, SW, NE, NW |
  | Disarm (crouched, fiddling paws) | 6 | 12 | loop | SE, SW, NE, NW |
  | Hit | 3 | 12 | once | SE, SW, NE, NW |
  | Repelled | 8 | 12 | once | SE, SW, NE, NW |
  | Slowed (overlay) | 6 | 12 | loop | SE, SW, NE, NW |
  | Held by bouncer (overlay) | 6 | 12 | loop | SE, SW, NE, NW |
- **Prompt:**

  ```text
  A hunched, chubby raccoon close to a full tile tall, mid-step with a small burlap sack slung over one shoulder. Warm grey-brown fur #7D6A5C with black fur on the paws, a black eye mask over bright cheeky eyes, white muzzle, and a ringed striped tail. Round ears, tiny clever hands, a slightly guilty grin. Chunky chibi build, head about 42 percent of height, soft fur clumps at the cheeks. View: tactical
  ```

### Shielded raccoon (`shielded`)

- **Name:** Shielded raccoon / Ratonul cu scut
- **Role:** Armored raccoon that veterans target first. **Shield wall:** the enemies within 1 tile behind it on its path take 30% less damage.
- **Silhouette:** Raccoon holding a pot lid as a round shield in front, about a full tile.
- **Colors and materials:** Raccoon fur, dented steel pot lid with a knob, a dish-towel cape.
- **States to show:** Walking with the lid raised, **shielding** (a faint arc of cover behind it reaching one tile; protected followers show a small lid icon), hit (clang spark on the lid), repelled (lid rolls away).
- **Facing:** Four directions (SE, SW, NE, NW; all four drawn because the lid and cape are on one side); the lid always faces forward.
- **Concept image:** none.
- **Sprite:** tactical view; `large` canvas 192 × 192 px; anchor (96, 176); layer `unit`. Separate shadow ellipse layer; the cover arc is a separate ground overlay (`ground_fx`) and the small lid marker for protected followers is an `icon` overlay on those mobs.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Walk (lid raised) | 8 | 12 | loop | SE, SW, NE, NW |
  | Shield arc (overlay) | 6 | 12 | loop | SE, SW, NE, NW |
  | Hit | 3 | 12 | once | SE, SW, NE, NW |
  | Repelled (lid rolls away) | 8 | 12 | once | SE, SW, NE, NW |
  | Slowed (overlay) | 6 | 12 | loop | SE, SW, NE, NW |
  | Held by bouncer (overlay) | 6 | 12 | loop | SE, SW, NE, NW |
- **Prompt:**

  ```text
  A sturdy raccoon about a full tile tall, standing braced and holding a round dented steel pot lid with a knob out in front like a shield. Warm grey-brown fur #7D6A5C, a black eye mask, ringed tail, determined squint. A checked cream and sky blue dish-towel cape ties at the neck. Lid in tin_grey #6F7480 with a scuffed rim and soft highlights. Chunky chibi proportions. View: tactical
  ```

### Odd sock (`sock`)

- **Name:** Odd sock / Ciorapul desperecheat
- **Role:** Household Rebellion mob, from wave 8 (v1 rules only). A single draw spawns a **pair** of two socks a few ticks apart at the main entrance, each the other's partner. When one is repelled, its partner **speeds up** to 150 percent of its speed for the rest of the wave. A sock that leaks does not speed up its partner. Ground route, shortest path; sturdier than a dust bunny, frailer than a wind-up mouse.
- **Silhouette:** A stubby knitted sock walking on its own, about half a tile tall, the toe leaning forward and the cuff flopping like a hat. The two socks of a pair are a visible matching set.
- **Colors and materials:** Chunky wool knit in `rose` and `cream` stripes; the partner is the mirror colorway (`cream` and `rose`). Darned patches in `mustard`, two button eyes, a slightly worn heel.
- **States to show:** Walking (hops forward toe first), **alone** (the partner was just repelled: the sock stops, looks around, then bolts with a dust trail and a small motion-line aura that stays for the wave), hit, repelled (goes limp, a tiny puff of lint). The wave preview shows two socks joined by a small yarn thread.
- **Facing:** Four directions (SE, SW, NE, NW; SE and NE drawn, others mirrored).
- **Concept image:** none.
- **Sprite:** tactical view; `unit` canvas 128 × 128 px; anchor (64, 112); layer `unit`. Separate shadow ellipse layer; the motion-line aura is an `fx` overlay, and the pair's yarn thread appears in the preview only.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Walk (toe-first hops) | 8 | 12 | loop | SE, NE (mirrored) |
  | Alone (looks around, then bolts) | 6 | 12 | once | SE, NE (mirrored) |
  | Run (hasted, dust trail) | 8 | 16 | loop | SE, NE (mirrored) |
  | Hit | 3 | 12 | once | SE, NE (mirrored) |
  | Repelled (goes limp, lint puff) | 8 | 12 | once | SE, NE (mirrored) |
  | Slowed (overlay) | 6 | 12 | loop | SE, NE (mirrored) |
  | Held by bouncer (overlay) | 6 | 12 | loop | SE, NE (mirrored) |
- **Prompt:**

  ```text
  A chubby knitted wool sock walking by itself, about half a tile tall, the toe leaning forward like a snout and the ribbed cuff flopping over like a floppy hat. Chunky knit in rose #E58FA8 and cream #F6E7D0 stripes with a few mustard #E3B341 darned patches, two shiny button eyes on the foot, a worn heel and a loose thread trailing behind. Mischievous, a little lost. Chunky chibi build. View: tactical
  ```

### Stomping slipper (`slipper`)

- **Name:** Stomping slipper / Papucul tropăitor
- **Role:** Household Rebellion mob, from wave 12 (v1 rules only). Sturdier than a raccoon, slower than a shielded raccoon, on the basic shortest route. **Stomp:** the first trap it crosses (any trap that slows or triggers: a wrapper, mine or lure) is stomped flat and out of action for 120 ticks; the trap does not trigger or slow the slipper, then works again for everyone. Tuna maki stops the stomp like it stops a disarm, and the slipper keeps its stomp for a later trap.
- **Silhouette:** A fluffy house slipper about a tile long, the open heel at the back and a thick sole that slaps the floor.
- **Colors and materials:** Terry-cloth in `sky` blue with a cream fleece lining, a worn rubber sole in `ink`, a little bobble on the toe.
- **States to show:** Walking (flop and slap), **stomping** (rears up and slams down; the trap squashes flat with dizzy stars and a grey "stomped" tag, then re-inflates after 120 ticks), hit, repelled (flips over, sole up).
- **Facing:** Four directions (SE, SW, NE, NW; SE and NE drawn, others mirrored).
- **Concept image:** none.
- **Sprite:** tactical view; `unit` canvas 128 × 128 px; anchor (64, 112); layer `unit`. Separate shadow ellipse layer. The flattened trap is a squashed variant of that trap's own sprite plus an `icon` "stomped" tag overlay on it, removed when the trap recovers.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Walk (flop and slap) | 8 | 12 | loop | SE, NE (mirrored) |
  | Stomp (rears up, slams down) | 8 | 12 | once | SE, NE (mirrored) |
  | Hit | 3 | 12 | once | SE, NE (mirrored) |
  | Repelled (flips sole up) | 8 | 12 | once | SE, NE (mirrored) |
  | Slowed (overlay) | 6 | 12 | loop | SE, NE (mirrored) |
  | Held by bouncer (overlay) | 6 | 12 | loop | SE, NE (mirrored) |
- **Prompt:**

  ```text
  A plump fluffy house slipper about a tile long, walking on its own, seen three-quarter from the front. Sky blue #8EC3DE terry-cloth upper with a cream #F6E7D0 fleece lining peeking out of the open heel, a thick worn dark-plum #4A3346 rubber sole, a small bobble on the toe and two sleepy but stubborn eyes under the toe cap. Heavy and slap-footed, slightly grumpy. Chunky chibi build. View: tactical
  ```

### Clockwork beetle (`beetle`)

- **Name:** Clockwork beetle / Gândacul mecanic
- **Role:** Small, slow, steady. **Burrow:** every 6 tiles it goes under the floor for 2 tiles, where it cannot be targeted and triggers no traps or crew swipes.
- **Silhouette:** Brass beetle with a gear on its back, under half a tile.
- **Colors and materials:** Polished brass shell, copper legs, a turning gear.
- **States to show:** Walking (gear turning), **burrowing** (digs down in a puff of carpet fluff), underground (only a moving bump and small dust trail, clearly untargetable), resurfacing, hit, repelled (gear pops off).
- **Facing:** Four directions (SE, SW, NE, NW; SE and NE drawn, others mirrored).
- **Concept image:** none.
- **Sprite:** tactical view; `small` canvas 96 × 96 px; anchor (48, 80); layer `unit`. Separate shadow ellipse layer. While underground it uses the carpet bump and dust trail overlay (`fx`) instead of the body.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Walk (gear turning) | 8 | 12 | loop | SE, NE (mirrored) |
  | Burrow (digs down, carpet fluff puff) | 8 | 12 | once | SE, NE (mirrored) |
  | Underground (bump and dust trail, overlay) | 6 | 12 | loop | SE, NE (mirrored) |
  | Resurface | 8 | 12 | once | SE, NE (mirrored) |
  | Hit | 3 | 12 | once | SE, NE (mirrored) |
  | Repelled (gear pops off) | 8 | 12 | once | SE, NE (mirrored) |
  | Slowed (overlay) | 6 | 12 | loop | SE, NE (mirrored) |
  | Held by bouncer (overlay) | 6 | 12 | loop | SE, NE (mirrored) |
- **Prompt:**

  ```text
  A small polished clockwork beetle, under half a tile long, shell of shiny brass (mustard #E3B341) with copper legs and a round gear turning on its back. Tiny rivets along the shell edge, little antennae like wound springs, round dark eyes with a cheerful glint. Smooth dome-shaped body, six short chunky legs mid-stride. Toy-like with soft warm reflections. View: tactical
  ```

### Cushion crawler (`crawler`)

- **Name:** Cushion crawler / Târâtorul de perne
- **Role:** Toughest regular mob, slowest. **Settle in:** if it reaches the Nap Spot it stays and drains 2 comfort every 20 ticks until repelled, instead of a single large comfort loss.
- **Silhouette:** A caterpillar made of stacked cushions, about a tile and a half long.
- **Colors and materials:** Patterned upholstery segments, tassels for feet, button eyes.
- **States to show:** Crawling (segments ripple), **settled in** (curled up on the Nap Spot, eyes half closed, a slow pulsing drain cue on the comfort meter), hit (feathers puff out), repelled (deflates).
- **Facing:** Four directions (SE, SW, NE, NW; SE and NE drawn, others mirrored).
- **Concept image:** none.
- **Sprite:** tactical view; `large` canvas 192 × 192 px; anchor (96, 176) at the middle of the body; layer `unit`. Separate shadow ellipse layer; the comfort-drain pulse cue is a UI element, not part of the sprite.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Crawl (segments ripple) | 8 | 12 | loop | SE, NE (mirrored) |
  | Settle in (curls up on the Nap Spot) | 8 | 12 | once | SE, NE (mirrored) |
  | Settled (eyes half closed, slow breathing) | 6 | 8 | loop | SE, NE (mirrored) |
  | Hit | 3 | 12 | once | SE, NE (mirrored) |
  | Repelled (deflates) | 8 | 12 | once | SE, NE (mirrored) |
  | Slowed (overlay) | 6 | 12 | loop | SE, NE (mirrored) |
  | Held by bouncer (overlay) | 6 | 12 | loop | SE, NE (mirrored) |
- **Prompt:**

  ```text
  A caterpillar made of five stacked plump cushions, about a tile and a half long, rising in a gentle wave. Each segment a different upholstery pattern in rose #E58FA8, cream #F6E7D0, sky #8EC3DE and wood-brown stripes, with piped seams and small buttons. Little tassels as feet, two big button eyes and a sleepy smile on the front cushion. Soft, squishy and heavy. View: tactical
  ```

## Bosses

Bosses are scripted encounters, not regular mobs. Slow consumables cannot be used on Chonkinator or Vacuum waves, so neither boss needs a slowed state.

### Chonkinator (`boss`, `chonkinator`)

- **Name:** Chonkinator / Chonkinator
- **Role:** The huge house cat who climbs the whole tower to claim the Nap Spot. He is the standard and endurance finale and the V1 wave-10 milestone. He walks through every floor in turn from a seeded entrance, across and then up or down to the Nap Spot, brushing one seeded attachment slot per floor. Every element he bumps into drains his stamina; flimsy ones are destroyed (permanently, leaving space to rebuild) while walls and higher-level elements hold, wrappers cost him extra, and mines go off on him. Crewed weapons fire at him throughout. On the top floor he **occupies** the Nap Spot and drains comfort every 20 ticks while tiring himself. He leaves when his stamina runs out (**exhausted**); comfort reaching zero loses the run. The feather lure does nothing to him, but a laser pointer (not in the v0.1 rules) makes him **chase the red dot** for 60 ticks, losing 30 stamina.
- **Silhouette:** An enormous round tabby, about two by two tiles, belly swaying, tail like a feather duster. Always larger than any structure he passes.
- **Colors and materials:** Orange and cream tabby with a white bib, a heavy jingling bell collar, a smug face.
- **States to show:**
  - **Climbing:** heavy plodding walk, a floor-shake cue on each step, a small "Floor N" banner as he reaches a new floor. Intel can preview his route per floor as ghost paw prints.
  - **Bumping:** shoulders into a structure with a "bonk" cue; the structure either holds (wobbles, a stamina chip flies off him) or collapses into cardboard rubble. A mine bursts under him; he trips over a wrapper's crinkly plastic.
  - **Brushing a slot:** leans on a station on the outside wall, which creaks or falls.
  - Hit by weapons: yarn and stones bounce off his fluff, a stamina bar ticks down.
  - **Occupying:** flopped across the Nap Spot (spilling over the bed), kneading, the comfort meter draining in pulses, his own stamina bar also draining slowly.
  - **Chasing the red dot** — The laser distraction holds Chonkinator on his tile. He turns to follow a [red dot](#laser-pointer-laser_pointer) hopping across his paws. His climb and contact stop, and defenders keep firing.
  - **Exhausted:** a huge yawn, eyelids drooping, then waddling off the edge to "nap elsewhere".
  - Victory variant (V1 milestone): his retreat opens a ladder to the next floor.
- **Facing:** Eight directions while climbing and chasing the laser dot (SE, SW, NE, NW, S, N, E, W; SE, NE, E, S, N drawn, SW, NW, W mirrored); front-on (S) while occupying.
- **Concept image:** `visual-references/02-tower-overview.png` for scale against the tower.
- **Sprite:** tactical and tower views; `boss` canvas 384 × 384 px in both views; anchor (192, 352); layer `unit`. Separate shadow ellipse layer. The collar bell is part of the body; floor-shake rings, fur puffs and the "Floor N" banner are `fx` and `ui` sprites. Tower-view poses use the tower suffix and sit on the exterior frame.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Climb (heavy plodding walk) | 8 | 12 | loop | SE, NE, E, S, N (SW, NW, W mirrored) |
  | Bump (shoulders into a structure) | 6 | 12 | once | SE, NE, E, S, N (SW, NW, W mirrored) |
  | Brush a slot (tower view, leans on the station) | 6 | 12 | once | E, SE, NE (mirrored) |
  | Hit by weapons | 3 | 12 | once | SE, NE, E, S, N (SW, NW, W mirrored) |
  | Occupy (flopped on the Nap Spot, kneading) | 6 | 8 | loop | S (front-on) |
  | Chase start (freezes, pupils wide) | 4 | 12 | once | SE, NE, E, S, N (SW, NW, W mirrored) |
  | Chase red dot (pounce and spin) | 8 | 12 | loop | SE, NE, E, S, N (SW, NW, W mirrored) |
  | Chase end (sits up, licks a paw) | 6 | 12 | once | SE, NE, E, S, N (SW, NW, W mirrored) |
  | Exhausted (yawn, waddles off) | 10 | 12 | once | SE, NE, E, S, N (SW, NW, W mirrored) |
  | Victory retreat (tower view) | 8 | 12 | once | SE, NE, E, S, N (SW, NW, W mirrored) |
- **Prompt:**

  ```text
  An enormous round tabby house cat, about two by two tiles, sitting up heavy and smug, belly swaying. Orange and cream tabby stripes (mustard #E3B341 and cream #F6E7D0), a white bib, a heavy brass jingle-bell collar, round ears, half-lidded confident eyes. Tail like a fat feather duster curling to one side. Chunky chibi build, huge paws. Clearly far bigger than any furniture beside it. View: tactical
  ```

### Great Dustball (`great_dustball`)

- **Name:** The Great Dustball / Marele Ghemotoc de Praf
- **Role:** The optional V1 challenge, unlocked by producing 8 treats and accepted once per generation from the Conclave before a wave that does not end a floor. It rolls in late through the main entrance, sturdy and slow. When repelled it **splits** into 3 dust bunnies, which in turn burst into dust motes. Stopping it and all its fragments before any reach the Nap Spot wins 12 fish; one arrival loses the challenge.
- **Silhouette:** A giant dust bunny, about one and a half tiles, lumpy rather than round, with many ear tufts and debris orbiting it.
- **Colors and materials:** Grey-beige fluff matted with hair, a lost sock, a bottle cap, a crayon and string trailing behind.
- **States to show:** Rolling walk (debris tumbling), hit (big fluff puffs), **splitting** (bulges, then pops into three dust bunnies that scatter one tile apart), challenge won (a fish reward burst), escaped (a red "challenge lost" puff at the Nap Spot). The challenge card in the Conclave shows a jar of treats with the Dustball looming behind.
- **Facing:** Four directions (SE, SW, NE, NW; SE and NE drawn, others mirrored); the body is round, so only the tufts lean into travel.
- **Concept image:** `visual-references/02-tower-overview.png` for household scale.
- **Sprite:** tactical view; `large` canvas 192 × 192 px; anchor (96, 176); layer `unit`. Separate shadow ellipse layer; the orbiting debris is baked in, and the reward burst and "challenge lost" puff are `fx` sprites. Its three bunnies use the `bunny` sprite.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Roll (debris tumbling) | 8 | 12 | loop | SE, NE (mirrored) |
  | Hit | 3 | 12 | once | SE, NE (mirrored) |
  | Split (bulges, pops into three bunnies) | 10 | 12 | once | SE, NE (mirrored) |
  | Slowed (overlay) | 6 | 12 | loop | SE, NE (mirrored) |
- **Prompt:**

  ```text
  A giant lumpy dust bunny about one and a half tiles wide, a matted heap of grey-beige fluff (dust_grey #9C9AA6, carpet_beige #E8CBA0) with many droopy ear tufts. Tangled hair and lint, a lost striped sock, a shiny bottle cap, a red crayon and a trail of string stuck in it or orbiting. Small dark bead eyes deep in the fuzz. Shaggy and ragged edges, comically big. View: tactical
  ```

### Squirrel Kingpin (`squirrel_kingpin`)

- **Name:** The Squirrel Kingpin / Regele Veverițelor
- **Role:** The tier 2 optional V1 challenge, the boss of the Squirrel Syndicate. It is offered once the tower has two floors and 8 treats were produced, once per generation, from the Conclave before a wave that does not end a floor. He arrives late through the main entrance with an escort of 3 squirrel pickpockets right behind him, and takes the threat-weighted route like a raccoon. He is far tougher than a pickpocket. If he reaches the Nap Spot he **steals 15 fish** (as many as there are) and escapes, instead of costing comfort, and the challenge is lost. Repelling him and clearing the wave wins 18 fish. His escort are ordinary pickpockets: they steal as usual but do not decide the challenge.
- **Silhouette:** A big, upright grey squirrel, about a tile and a quarter, broader than a pickpocket, with an enormous bushy tail curled like a question mark.
- **Colors and materials:** Grey-brown fur, a tiny pinstripe waistcoat, a gold acorn-cap crown worn at an angle, a bulging sack of stolen fish over one shoulder.
- **States to show:** Swaggering walk with the escort fanned out behind, hit (fur bristles, the crown wobbles), **stealing** (dips into the Nap Spot's fish bowl, the sack bulging, a fish counter dropping by 15), escaped (darts off with the sack, a red "challenge lost" puff), repelled (drops the crown and scampers off), challenge won (a fish reward burst). The challenge card in the Conclave shows the Kingpin on a stack of fish crates.
- **Facing:** Four directions (SE, SW, NE, NW; all four drawn because the sack hangs on one shoulder), like the pickpocket.
- **Concept image:** `visual-references/02-tower-overview.png` for household scale.
- **Sprite:** tactical view; `large` canvas 192 × 192 px; anchor (96, 176); layer `unit`. Separate shadow ellipse layer; the crown and sack are part of the body sprite. Escort pickpockets use the `squirrel` sprite; the reward burst and "challenge lost" puff are `fx` sprites.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Walk (swagger) | 8 | 12 | loop | SE, SW, NE, NW |
  | Hit | 3 | 12 | once | SE, SW, NE, NW |
  | Steal (dips into the fish bowl, sack bulges) | 8 | 12 | once | SE, SW, NE, NW |
  | Escape run (with the sack) | 6 | 12 | loop | SE, SW, NE, NW |
  | Repelled (drops the crown, scampers off) | 8 | 12 | once | SE, SW, NE, NW |
  | Slowed (overlay) | 6 | 12 | loop | SE, SW, NE, NW |
- **Prompt:**

  ```text
  A big, broad, upright squirrel about a tile and a quarter tall, standing with a swagger, a huge bushy tail curled like a question mark. Grey-brown fur #7D6A5C with a cream chest, a tiny pinstripe waistcoat in ink #4A3346 stripes, and a small gold acorn-cap crown tilted at an angle (mustard #E3B341). A lumpy sack hangs over one shoulder. Smug grin, bright eyes. Chibi proportions. View: tactical
  ```

### Moth Queen (`moth_queen`)

- **Name:** The Moth Queen / Regina Moliilor
- **Role:** The tier 3 optional V1 challenge. It is offered once the tower has three floors and 8 treats were produced, once per generation, from the Conclave before a wave that does not end a floor. She **flies** in late from the main entrance in a straight line to the Nap Spot, slowly, over walls and traps, so only slings and ballistas can hit her. Every 120 ticks while she is on the board she **hatches** a moth hatchling where she is, which flies on toward the Nap Spot. Hatchlings are dust moths that pay no reward and teach the crew nothing, so they cannot be farmed, and they do not decide the challenge. She stops hatching once repelled. Reaching the Nap Spot she costs 20 comfort and the challenge. Repelling her and clearing the wave wins 24 fish.
- **Silhouette:** A large moth, about a tile and a half across the wings, with feathery antennae and a long, egg-laden abdomen. Clearly larger than a dust moth.
- **Colors and materials:** Dusty lilac and ash-grey wings with eye spots, a soft silver fur collar, a crown of lint, scales drifting off her wings as glittering dust.
- **States to show:** Slow fluttering flight (dust trail), hit (scales burst), **hatching** (pauses, a cocoon drops and pops open into a small moth), repelled (spirals away, dust settling), escaped (settles on the Nap Spot, a red "challenge lost" puff), challenge won (a fish reward burst). The challenge card in the Conclave shows her silhouette against a lamp.
- **Facing:** Eight directions while flying (SE, SW, NE, NW, S, N, E, W; SE, NE, E, S, N drawn, SW, NW, W mirrored); wings tilt into travel.
- **Concept image:** `visual-references/02-tower-overview.png` for household scale.
- **Sprite:** tactical view; `large` canvas 192 × 192 px; anchor (96, 176) on the ground with the body drawn 48 px higher; layer `air`. The wings stay within 184 px; trailing dust glitter and the cocoon are `fx` sprites. Separate shadow ellipse layer on the floor.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Flight (slow fluttering, dust trail) | 6 | 12 | loop | SE, NE, E, S, N (SW, NW, W mirrored) |
  | Hit | 3 | 12 | once | SE, NE, E, S, N (SW, NW, W mirrored) |
  | Hatch (pauses, cocoon drops and pops) | 10 | 12 | once | SE, NE, E, S, N (SW, NW, W mirrored) |
  | Repelled (spirals away) | 8 | 12 | once | SE, NE, E, S, N (SW, NW, W mirrored) |
  | Settle (lands on the Nap Spot) | 8 | 12 | once | SE, NE, E, S, N (SW, NW, W mirrored) |
- **Prompt:**

  ```text
  A large regal moth, about a tile and a half across with wings open, seen from slightly above. Dusty lilac and ash-grey wings (dust_grey #9C9AA6 with carpet_lavender #B79AC8) with big eye spots and glittering scales, a soft silver fur collar, long feathery antennae, and a small crown made of tidy lint. Long plump abdomen below. Calm, a bit haughty expression. View: tactical
  ```

#### Moth hatchling (`moth_hatchling`)

- **Name:** Moth hatchling / Puiul de molie
- **Role:** What the Moth Queen hatches. A dust moth with a moth's stats that flies the Queen's line to the Nap Spot, but earns no fish or experience when repelled.
- **Silhouette:** A smaller, rounder dust moth with stubby wings and oversized antennae.
- **Colors and materials:** Paler than a dust moth, still damp from the cocoon, a little cocoon fluff stuck to it.
- **States to show:** Hatching (pops out of a cocoon), fluttering flight, hit, repelled (a puff of pale dust).
- **Facing:** Eight directions while flying (SE, SW, NE, NW, S, N, E, W; SE, NE, E, S, N drawn, SW, NW, W mirrored), like the dust moth.
- **Concept image:** none.
- **Sprite:** tactical view; `small` canvas 96 × 96 px; anchor (48, 80) on the ground with the body drawn 48 px higher; layer `air`. Separate soft ellipse shadow layer; the cocoon is an `fx` sprite.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Hatch (pops out of a cocoon) | 8 | 12 | once | SE, NE, E, S, N (SW, NW, W mirrored) |
  | Flight (fluttering) | 6 | 12 | loop | SE, NE, E, S, N (SW, NW, W mirrored) |
  | Hit | 3 | 12 | once | SE, NE, E, S, N (SW, NW, W mirrored) |
  | Repelled (puff of pale dust) | 8 | 12 | once | SE, NE, E, S, N (SW, NW, W mirrored) |
- **Prompt:**

  ```text
  A smaller, rounder baby dust moth, damp and a little wrinkled, with stubby pale wings and oversized feathery antennae. Pale cream-grey wings (cream #F6E7D0 with a hint of dust_grey #9C9AA6), a chubby fluffy white body, big shiny dark eyes, and a few strands of cocoon fluff stuck to it. Tiny and clumsy looking, wide-eyed and cute. View: tactical
  ```

### Roomba (`roomba`)

- **Name:** The Roomba / Aspiratorul robot Roomba
- **Role:** The tier 4 optional V1 challenge, not the Vacuum. It is offered once the tower has four floors and 8 treats were produced, once per generation, from the Conclave before a wave that does not end a floor. It drives in late along the ground from the main entrance on the shortest route, and it **rams stations**: the tick it arrives, and every 300 ticks while it is on the board, it destroys for good the production station on the lowest floor that still has one (its crew is displaced unhurt). The wave preview and the challenge card announce this in advance. Reaching the Nap Spot it costs 22 comfort and the challenge. Repelling it and clearing the wave wins 30 fish.
- **Silhouette:** A flat round robot vacuum about a tile across with a low bumper, a small dome sensor and a spinning side brush; much bigger than a regular mob.
- **Colors and materials:** Glossy charcoal and `steel blue` `#5C6F8A` shell with a pale ring light, a pair of stuck-on craft googly eyes on the front of the bumper that wobble as it drives (no drawn mouth or eyebrows), a scuffed bumper, `dust_grey` fluff caught in the brush; the household machines' steel blue ties it to the Vacuum while its low round shape keeps them distinct.
- **States to show:** Cruising (brush spinning, ring light green), **ramming** (the ring light flashes `alert` red, it lunges at the lowest station, which crumples into rubble with a puff of cardboard and dust; the displaced crew scatter unhurt), hit (bumper clunk, sparks of lint), repelled (stalls, the light fades, flips on its side), escaped (parks on the Nap Spot, a red "challenge lost" puff), challenge won (a fish reward burst).
- **Facing:** Four directions (SE, SW, NE, NW; SE and NE drawn, others mirrored); it is round, so the facing shows in the bumper and sensor.
- **Concept image:** none.
- **Sprite:** tactical view; `large` canvas 192 × 192 px; anchor (96, 176) at the middle of the body; layer `unit`. Separate shadow ellipse layer. The ring light, the brush spin and the ram impact (rubble, dust) are `fx` overlays. The tower view shows the rubble where the station stood.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Cruise (brush spinning) | 6 | 12 | loop | SE, NE (mirrored) |
  | Ram (red ring light, lunge, impact) | 10 | 12 | once | SE, NE (mirrored) |
  | Hit | 3 | 12 | once | SE, NE (mirrored) |
  | Repelled (stalls, flips on its side) | 8 | 12 | once | SE, NE (mirrored) |
  | Settle (parks on the Nap Spot) | 8 | 12 | once | SE, NE (mirrored) |
  | Slowed (overlay) | 6 | 12 | loop | SE, NE (mirrored) |
- **Prompt:**

  ```text
  A flat round robot vacuum cleaner about a tile across, seen from slightly above. Glossy charcoal shell with steel blue #5C6F8A accents and a pale glowing ring light, a low scuffed bumper, a small dome sensor on top and a spinning side brush with dust_grey #9C9AA6 fluff caught in it. Two stuck-on craft googly eyes (white plastic domes with loose black pupils) on the front of the bumper, slightly askew, its only face; no mouth. Chunky toy-like build, friendly not scary. View: tactical
  ```

### Vacuum (`vacuum`)

- **Name:** Vacuum / Aspiratorul
- **Role:** The V1 finale on the top floor. It cycles through stages: **approach** (rolls from an entrance to the Nap Spot), **charging** (a roar: while it lasts, every weapon fires 50% slower), **suction** (drains comfort in bursts; as it starts, the nearest unmanned trap within 3 tiles is sucked up and lost for good, with no refund), **recovering** (a break). Crewed weapons wear its stamina down throughout. Once its stamina is zero, the **cord** is exposed during the next break, and the motor keeps draining comfort slowly until a kitten **unplugs** it.
- **Silhouette:** An upright household vacuum, two tiles tall, with a hose, a wide floor nozzle and a long trailing power cord.
- **Colors and materials:** Scuffed household-machine `steel blue` `#5C6F8A` plastic body with red trim (handle grip, switch, cord hook), chrome tube, a clear dust canister swirling with fluff, a black rubber cord with a white plug, and a pair of stuck-on craft googly eyes above the headlamp that rattle when it roars; no drawn mouth: the intake is its "mouth" in the roar pose.
- **States to show:**
  - **Approach:** rolling slowly along its path, cord paying out behind, a distance counter to the Nap Spot.
  - **Charging (roar, noise):** body shaking, headlight on, sound-wave rings sweeping outward across the whole floor, every kitten covering its ears with both paws, and weapons visibly slowed (a faint muffled-note icon on each) until the roar ends.
  - **Suction:** nozzle at the Nap Spot, strong airflow lines, fluff and the blanket pulled in, comfort meter dropping in bursts.
  - **Suction pulls a trap:** on the first frame of suction the nearest unmanned trap or structure within 3 tiles (a wall, trap, bunker or shelf; never a crewed weapon or a station) wobbles, is tugged along the floor toward the nozzle with airflow streaks and vanishes into it with a puff of fluff, leaving its tile empty. No refund is shown.
  - **Recovering:** motor whirring down, canister settling, a lull.
  - **Stamina depleted, cord hidden:** dented, smoke wisps, but still running; the cord stays tucked behind it until the break.
  - **Cord exposed:** the plug glints in the open with a pulsing paw icon, the motor still humming and a slow comfort drain.
  - **Unplugged:** a kitten tugs the plug out with both paws, the vacuum sags and goes silent, fluff drifts down.
- **Facing:** Eight directions for the nozzle (SE, SW, NE, NW, S, N, E, W; SE, NE, E, S, N drawn, SW, NW, W mirrored); it moves left to right along its path and the nozzle always faces the Nap Spot.
- **Concept image:** none.
- **Sprite:** tactical and tower views; `boss` canvas 384 × 384 px in both views; anchor (192, 352); layer `unit`. Separate shadow ellipse layer; the cord is its own sprite (see Vacuum cord), the sound-wave rings (the roar), the kittens' covered-ears pose, the muffled-note icon on slowed weapons, airflow lines, the trap-pull streaks and vanishing puff, smoke wisps and drifting fluff are `fx` sprites. The tower-view suction pose faces the Nap Spot on the top floor.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Approach (rolling, cord paying out) | 8 | 12 | loop | SE, NE, E, S, N (SW, NW, W mirrored) |
  | Charging roar (shaking, headlight, sound rings) | 6 | 12 | loop | SE, NE, E, S, N (SW, NW, W mirrored) |
  | Roar rings (`fx`, expanding over the floor; kittens cover ears) | 8 | 12 | loop | Front-on, fixed camera |
  | Suction (nozzle down, airflow) | 6 | 12 | loop | SE, NE, E, S, N (SW, NW, W mirrored) |
  | Suction pulls a trap (`fx`, tug toward the nozzle, vanish in a puff) | 8 | 12 | once | Front-on, fixed camera |
  | Recovering (motor whirring down) | 8 | 12 | once | SE, NE, E, S, N (SW, NW, W mirrored) |
  | Hit | 3 | 12 | once | SE, NE, E, S, N (SW, NW, W mirrored) |
  | Depleted (dented, smoke wisps, still running) | 6 | 12 | loop | SE, NE, E, S, N (SW, NW, W mirrored) |
  | Cord exposed (plug glints, motor humming) | 6 | 12 | loop | SE, NE, E, S, N (SW, NW, W mirrored) |
  | Unplugged (sags and goes silent) | 8 | 12 | once | SE, NE, E, S, N (SW, NW, W mirrored) |
- **Prompt:**

  ```text
  An upright household vacuum cleaner, two tiles tall, with a scuffed steel blue #5C6F8A plastic body and red #D2424F trim on the handle grip and switch, a chrome tube and a coiled hose, a wide floor nozzle, a round headlamp, and two stuck-on craft googly eyes (white plastic domes with loose black pupils) just above the headlamp. A clear dust canister swirls with grey fluff. Chunky toy proportions, rounded edges, a faintly menacing but cartoonish look. Its charging pose has the intake open wide like a roaring mouth, with sound rings around it, and its suction pose pulls small floor traps toward the nozzle. View: tactical
  ```

### Vacuum cord (`vacuum_cord`)

- **Name:** Cord / Cablul
- **Role:** The way to win the finale. Hidden until the Vacuum's stamina is zero and a suction burst has ended; then the unplug action becomes available.
- **Silhouette:** A coiled black cord running from the Vacuum to a wall socket on the floor's edge, with a large white plug.
- **Colors and materials:** Black rubber, white plastic plug, brass prongs, a wall socket plate.
- **States to show** — Hidden until exposed. The coiled plug then appears in a pulsing gold circle beside the Vacuum. Tap it or the Unplug button to finish the fight.
- **Facing:** Fixed to the socket.
- **Concept image:** none.
- **Sprite:** tactical view; segments on the `tile` canvas 128 × 64 px, the plug and socket on the `tile_tall` canvas 128 × 128 px; anchor bottom-center of each footprint diamond; layer `structure`. Separate shadow layer; the glint and spark are `fx` sprites.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Hidden (tucked behind the body) | 1 | 8 | loop | Static |
  | Exposed (glint and pulsing highlight) | 4 | 8 | loop | SE, NE (mirrored) |
  | Being pulled (kitten bracing) | 6 | 12 | loop | SE, NE (mirrored) |
  | Unplugged (plug on floor, tiny spark) | 6 | 12 | once | SE, NE (mirrored) |
- **Prompt:**

  ```text
  A thick coiled black rubber power cord lying in loose loops on the floor, ending in a large white plastic plug with two brass prongs, next to a cream wall socket plate with two round holes. Glossy highlights along the cord, subtle seam lines, chunky toy proportions. A small warm glint on the plug draws the eye. View: tactical
  ```

### The Human (`human`)

- **Name:** The Human / Omul
- **Role:** The prestige event after a V1 victory. The Human rearranges the tower, starting a fresh seeded campaign with the generation counter raised by one. From generation 1 the tower is remixed (other starting stations and weapon, two kinds missing from the shop, one featured enemy) and a step harder (more enemies and sturdier bosses), with no power carried over.
- **Silhouette:** Never shown in full. A giant pair of hands, socked feet and a shadow at household scale, reaching down from above the tower.
- **Colors and materials:** Warm skin tones, a knitted sweater cuff, fluffy socks, a mug of tea set down beside the tower.
- **States to show:** Available (the Human's shadow falls across the victorious tower, a "rearrange" prompt), rearranging (hands lifting floors and setting down new ones, kittens hopping clear), new generation (a fresh tower with a small generation badge, e.g. "Gen 2").
- **Facing:** From above, toward the tower.
- **Concept image:** `visual-references/02-tower-overview.png` for scale.
- **Sprite:** tower view; `tower` canvas 1024 × 2048 px for the whole reach, hands and feet drawn as separate parts; anchor top-center; layer `fx`. The shadow is a separate full-tower dark overlay, the mug is a separate prop sprite on layer `fx`, and the generation badge is an `icon` sprite.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Shadow falls (available) | 6 | 8 | loop | Front-on |
  | Rearrange (hands lift and set floors) | 10 | 12 | once | Front-on |
  | New generation (fresh tower, badge) | 8 | 12 | once | Front-on |
- **Prompt:**

  ```text
  A giant pair of human hands reaching down from above, wearing a chunky knitted sweater cuff in cream #F6E7D0 and rose #E58FA8, warm skin tones, gentle fingers cupped as if lifting a toy. Beside them a pair of fluffy socks in sky #8EC3DE and a large mug of tea. Face never visible. Soft, huge scale, tender and careful gestures. View: tower
  ```
## Defenders

### Cushion bouncer (`bouncer`)

- **Name:** Cushion bouncer / Paznic de perne
- **Role:** Heavy blocker (not in the legacy v0.1 rules). Placed on a path tile and crewed by a kitten. Mobs still walk onto it; the first 2 to arrive are held there until repelled while the kitten swipes each for 5 stamina every 12 ticks. Any more squeeze past. Climbers clamber over it slowly; flyers pass overhead. It never breaks; an injured or missing kitten lets the held mobs go.
- **Silhouette:** A one-tile pillow fort: two stacked cushions as walls with a gap in front where the kitten stands, paws up like a bouncer.
- **Colors and materials:** Plump velvet cushions (deep red and mustard), a knitted throw as a roof, a tiny rope barrier on posts.
- **States to show:** Empty (no crew), crewed and waiting, **holding** (one or two mobs pressed against the cushions, the kitten glaring), **swiping** (quick paw swipe with a puff of fluff on each held mob), a mob squeezing past along the side, a gecko climbing over the cushions, kitten leaving when injured.
- **Facing:** Faces the incoming path direction, four diagonal facings SE, SW, NE, NW (SE and NE drawn, SW and NW mirrored).
- **Concept image:** none.
- **Sprite:** tactical view; `weapon` canvas 128 × 160 px; anchor (64, 128), bottom-center of the tile diamond; layer `structure`. The crew kitten is drawn on its own `unit` layer (128 × 128 px) behind the front cushion gap; mobs held at the cushions are normal `unit` sprites; a soft ellipse shadow sits on its own layer. The fort has one visual level (the code gives it no upgrade tiers) and is never destroyed.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Empty (no crew, fort only) | 1 | 8 | static | SE, NE (mirrored) |
  | Crewed, waiting | 6 | 8 | loop | SE, NE (mirrored) |
  | Holding (one or two mobs pressed against the cushions, kitten glaring) | 6 | 8 | loop | SE, NE (mirrored) |
  | Swiping (paw swipe, fluff puff on each held mob) | 6 | 12 | once | SE, NE (mirrored) |
  | Kitten leaving when injured | 8 | 12 | once | SE, NE (mirrored) |
  | Buffed by power treat (overlay) | 6 | 12 | loop | SE, NE (mirrored) |
  | Buffed by sushi (overlay) | 6 | 12 | loop | SE, NE (mirrored) |

- **Prompt:**

  ```text
  A one-tile pillow fort, two plump velvet cushions stacked as walls in deep red #A8303C and mustard #E3B341, a knitted cream #F6E7D0 throw draped over the top as a roof, a gap in the front for a small kitten to stand, and a tiny rope barrier on two wooden #9A6440 posts across the entrance. Soft fluffy seams and tassel corners, chunky rounded shapes, about knee height to a kitten. View: tactical
  ```

## Weapons

Weapons are crewed by one kitten each and do nothing without one. They upgrade to level 3 for fish and scrap; each level adds damage but not range. Only slings and ballistas can hit flyers; cannons never aim at dust moths. Each level should read at a glance through added parts, not just a color shift.

### Yarn cannon (`cannon`)

- **Name:** Yarn cannon / Tun
- **Role:** The all-round starter weapon: range 3, a steady rate, solid damage. Ground targets only.
- **Silhouette:** A stubby cannon made from a cardboard tube on a toy-wagon base, one tile, a kitten seated behind it.
- **Colors and materials:** Cardboard tube wrapped in washi tape, wooden spool wheels, a basket of yarn balls as ammunition.
- **States to show:**
  - L1: plain tube, one wheel pair, small yarn basket.
  - L2: tube reinforced with a second tape band and a bottle-cap sight, bigger basket.
  - L3: double-wrapped tube with a brass-coloured muzzle ring, a cushion seat for the kitten, a heaping basket.
  - Uncrewed (tube pointing down), aiming, firing (recoil hop, puff of lint), destroyed by Chonkinator (tube crushed flat).
- **Facing:** Four diagonal facings SE, SW, NE, NW (SE and NE drawn, SW and NW mirrored), plus the barrel turning toward its target.
- **Concept image:** `visual-references/03-carpenter-atlas.png` for prop construction.
- **Sprite:** tactical view; `weapon` canvas 128 × 160 px; anchor (64, 128), bottom-center of the tile diamond; layer `structure`. The crew kitten is drawn on its own `unit` layer (128 × 128 px) seated behind the tube; the shadow ellipse is a separate layer. The tube is drawn as a separate rotating part so it can turn toward its target in the four diagonal facings (SE and NE drawn, SW and NW mirrored). Level 3 is the maximum (levels 1, 2 and 3).
- **Animations:** Level files are `cannon_<state>_l1`, `_l2`, `_l3` (the same animations for each level).

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Unmanned (empty seat, resting pose), L1 / L2 / L3 | 1 | 8 | static | SE, NE (mirrored) |
  | Manned idle (kitten waiting), L1 / L2 / L3 | 6 | 8 | loop | SE, NE (mirrored) |
  | Aiming (tube turns toward target) | 4 | 12 | once, holds last frame | SE, NE (mirrored) |
  | Firing (recoil hop, lint puff) | 6 | 12 | once | SE, NE (mirrored) |
  | Buffed by power treat (overlay) | 6 | 12 | loop | SE, NE (mirrored) |
  | Buffed by sushi (overlay) | 6 | 12 | loop | SE, NE (mirrored) |
  | Destroyed by Chonkinator (tube crushed flat into cardboard rubble) | 8 | 12 | once | SE (mirrored) |

- **Prompt:**

  ```text
  A stubby toy cannon: a fat cardboard #C99A62 tube wrapped in cream washi tape bands, mounted on a small toy wagon with two wooden #9A6440 spool wheels, a woven basket of yarn red #D2424F yarn balls beside it, an empty cushioned seat behind the tube. Level 1 is plain with one wheel pair and a small basket. Chunky, rounded, about one tile wide. View: tactical
  ```

### Slingshot (`sling`)

- **Name:** Slingshot / Praștie
- **Role:** Short range 2, fastest rate, light damage. Hits ground mobs and flyers.
- **Silhouette:** A Y-shaped twig slingshot propped on a clothespin stand, one tile, a kitten pulling the band.
- **Colors and materials:** Pale twig, a hair-tie band, a dish of dried beans and pebbles as ammo.
- **States to show:**
  - L1: single hair-tie band, small dish.
  - L2: doubled band and a taped grip.
  - L3: a sturdier fork lashed with string, three bands, a felt pouch.
  - Uncrewed, aiming up at a flyer (band pulled skyward), firing, destroyed (fork snapped).
- **Facing:** Four diagonal facings SE, SW, NE, NW (SE and NE drawn, SW and NW mirrored); tilts upward when targeting a moth.
- **Concept image:** `visual-references/03-carpenter-atlas.png`.
- **Sprite:** tactical view; `weapon` canvas 128 × 160 px; anchor (64, 128), bottom-center of the tile diamond; layer `structure`. The crew kitten is drawn on its own `unit` layer (128 × 128 px) holding the band; the shadow ellipse is a separate layer. The fork and band are a rotating part that turns in the four diagonal facings (SE and NE drawn, SW and NW mirrored) and tilts up when aiming at a flyer. Level 3 is the maximum.
- **Animations:** Level files are `sling_<state>_l1`, `_l2`, `_l3`.

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Unmanned (empty stand, band slack), L1 / L2 / L3 | 1 | 8 | static | SE, NE (mirrored) |
  | Manned idle (kitten holding band), L1 / L2 / L3 | 6 | 8 | loop | SE, NE (mirrored) |
  | Aiming at ground target | 4 | 12 | once, holds last frame | SE, NE (mirrored) |
  | Aiming up at a flyer (band pulled skyward) | 4 | 12 | once, holds last frame | SE, NE (mirrored) |
  | Firing | 6 | 12 | once | SE, NE (mirrored) |
  | Buffed by power treat (overlay) | 6 | 12 | loop | SE, NE (mirrored) |
  | Buffed by sushi (overlay) | 6 | 12 | loop | SE, NE (mirrored) |
  | Destroyed by boss (fork snapped into rubble) | 8 | 12 | once | SE (mirrored) |

- **Prompt:**

  ```text
  A Y-shaped slingshot made of a pale twig fork propped on a wooden clothespin stand, a stretchy rose #E58FA8 hair-tie band across the fork, a small ceramic dish of dried beans and gray pebbles beside it, an empty seat space behind. Level 1 shows one band and a small dish. Light, skinny, handmade, about one tile footprint. View: tactical
  ```

### Yarn ballista (`ballista`)

- **Name:** Yarn ballista / Balistă cu ghemuri
- **Role:** Longest range 5, slow, heavy hits. Hits ground mobs and flyers. Sold in endurance and V1.
- **Silhouette:** A crossbow-on-legs built from pencils and rulers, one tile but taller than the cannon, a kitten cranking the winch.
- **Colors and materials:** Yellow pencils, a wooden ruler for the arm, knitting-needle bolts with yarn fletching, a thread-spool winch.
- **States to show:**
  - L1: single ruler arm, two pencils as legs.
  - L2: double arm and a tripod of three pencils.
  - L3: a reinforced arm, a cotton-reel sight and a quiver of colored needle bolts.
  - Uncrewed, winding (slow crank), aiming up at a flyer, firing (big twang), destroyed (arm snapped).
- **Facing:** Four diagonal facings SE, SW, NE, NW (SE and NE drawn, SW and NW mirrored); tilts upward for flyers.
- **Concept image:** `visual-references/03-carpenter-atlas.png`.
- **Sprite:** tactical view; `weapon` canvas 128 × 160 px; anchor (64, 128), bottom-center of the tile diamond; layer `structure`. It is the tallest weapon and fills the canvas height, so keep the 4 px padding. The crew kitten is drawn on its own `unit` layer (128 × 128 px) at the winch; the shadow ellipse is a separate layer. The arm is a rotating part turning in the four diagonal facings (SE and NE drawn, SW and NW mirrored) and tilts up for flyers. Level 3 is the maximum.
- **Animations:** Level files are `ballista_<state>_l1`, `_l2`, `_l3`.

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Unmanned (empty winch, arm relaxed), L1 / L2 / L3 | 1 | 8 | static | SE, NE (mirrored) |
  | Manned idle (kitten at winch), L1 / L2 / L3 | 6 | 8 | loop | SE, NE (mirrored) |
  | Winding (slow crank) | 8 | 8 | loop | SE, NE (mirrored) |
  | Aiming at ground target | 4 | 12 | once, holds last frame | SE, NE (mirrored) |
  | Aiming up at a flyer | 4 | 12 | once, holds last frame | SE, NE (mirrored) |
  | Firing (big twang) | 6 | 12 | once | SE, NE (mirrored) |
  | Buffed by power treat (overlay) | 6 | 12 | loop | SE, NE (mirrored) |
  | Buffed by sushi (overlay) | 6 | 12 | loop | SE, NE (mirrored) |
  | Destroyed by boss (arm snapped into rubble) | 8 | 12 | once | SE (mirrored) |

- **Prompt:**

  ```text
  A tall crossbow-on-legs built from school supplies: two yellow #E3B341 pencils as legs with pink eraser tips, a long wooden #9A6440 ruler as the bow arm, a cream thread spool as the winch, one knitting-needle bolt with yarn red #D2424F fletching laid in the groove, an empty seat beside the winch. Level 1 has a single ruler arm. Taller than a cannon, chunky and handmade. View: tactical
  ```

## Traps and structures

Traps and structures need no crew. The wrapper, mine, lure, spring paw, suspicious cucumber and scratching post upgrade to level 3. A raccoon disarms the first mine, wrapper, gravity shelf, spring paw, cucumber or scratching post on its route. Dust moths fly over all of them.

### Sacred Plastic Wrapper (`wrapper`)

- **Name:** Sacred Plastic Wrapper / Ambalaj
- **Role:** Slows every ground mob crossing its tile (more per level) and makes smart routers avoid it. Chonkinator loses extra stamina on it.
- **Silhouette:** A flat crinkled sheet of plastic (bubble wrap or a crisp packet) taped down over one tile.
- **Colors and materials:** Glossy translucent plastic with highlights, a printed snack logo shape (generic, no brands), tape corners.
- **States to show:** L1 single sheet, L2 doubled with more crinkles, L3 bubble wrap layered on top; a mob slowed on it (feet sticking, crinkle lines), disarmed by a raccoon (peeled back with a red "off" tag), burst by Chonkinator.
- **Facing:** None.
- **Concept image:** `visual-references/01-tactical-view.png`.
- **Sprite:** tactical view; `tile_tall` canvas 128 × 128 px; anchor (64, 96), the tile center; layer `structure`. The sheet is flat, so its height is small; mobs crossing it are drawn on the `unit` layer above it. A soft ellipse shadow is a separate layer. Level 3 is the maximum.
- **Animations:** Level files are `wrapper_<state>_l1`, `_l2`, `_l3`.

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Idle (sheet crinkling slightly), L1 / L2 / L3 | 6 | 8 | loop | none (symmetric) |
  | Mob slowed on it (feet sticking, crinkle lines) | 6 | 12 | loop | none (symmetric) |
  | Disarmed by raccoon (peeled back, red off tag) | 4 | 12 | once, holds last frame | none (symmetric) |
  | Destroyed by Chonkinator (burst into scraps) | 8 | 12 | once | none (symmetric) |

- **Prompt:**

  ```text
  A flat crinkled sheet of glossy translucent plastic taped down over one floor tile, bubble-wrap style, with soft sky #8EC3DE tinted highlights, a generic printed snack shape with no readable text on it, and four strips of cream #F6E7D0 tape at the corners. Level 1 is a single thin sheet with a few crinkle lines. Light catches the folds. View: tactical
  ```

### Edifice of Claws (`wall`)

- **Name:** Edifice of Claws / Zid
- **Role:** Blocks its tile completely, so ground mobs route around it. A placement that would seal every route is refused. Curtain geckos climb over it slowly; Chonkinator cannot break it.
- **Silhouette:** A one-tile block of sisal-wrapped scratching post sections and cardboard boxes, about knee height to a kitten.
- **Colors and materials:** Rough sisal rope, corrugated cardboard, claw marks.
- **States to show:** Intact, a refused placement ghost (red outline across the sealed route), a gecko clinging to it, Chonkinator bumping it (wobble, holds).
- **Facing:** None; corner and straight joins should tile neatly when walls touch.
- **Concept image:** `visual-references/03-carpenter-atlas.png`.
- **Sprite:** tactical view; `tile_tall` canvas 128 × 128 px; anchor (64, 96), the tile center; layer `structure`. Edges are drawn so neighboring walls join: straight and corner variants. The shadow ellipse is a separate layer. The wall has one level.
- **Animations:** Static. Variants: `wall_single.png`, `wall_straight_x.png`, `wall_straight_y.png`, `wall_corner.png`, `wall_ghost_refused.png` (red outline across the sealed route, `alert` #E2553D, drawn on `ui`). Animated rows:

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Gecko clinging to it (overlay on `unit` layer) | 6 | 8 | loop | SE, NE (mirrored) |
  | Chonkinator bumping it (wobble, holds) | 6 | 12 | once | SE, NE (mirrored) |
  | Refused placement ghost pulse | 4 | 8 | loop | none (symmetric) |

- **Prompt:**

  ```text
  A one-tile low block of sisal-wrapped scratching post sections and corrugated cardboard boxes, about knee height to a kitten. Rough sisal #D6B077 rope twist wound round short posts, cardboard #C99A62 boxes with visible flutes stacked beside them, a few pale claw scratch marks on the rope, chunky and sturdy with softly rounded edges. View: tactical
  ```

### Mine (`mine`)

- **Name:** Mine / Mină
- **Role:** A ground enemy triggers a ring and a damage number. Hits ground enemies within 1 tile, then recharges. Bought or crafted by the Toy Workshop. Goes off on Chonkinator too.
- **Silhouette:** A squeaky toy (rubber ball or wind-up frog) half buried in the floor covering.
- **Colors and materials:** Bright rubber, a red squeaker button on top.
- **States to show:** Armed (button up, faint glow), triggered (squeak burst ring covering the neighboring tiles), recharging (button slowly rising, dimmed), L2 and L3 (bigger toy, extra stripe), disarmed by a raccoon (red "off" tag), destroyed.
- **Facing:** None.
- **Concept image:** none.
- **Sprite:** tactical view; `tile_tall` canvas 128 × 128 px; anchor (64, 96), the tile center; layer `structure`; the blast ring is a separate `fx` sprite (128 × 128 px, drawn on `ground_fx`). The toy sits half buried. Level 3 is the maximum.
- **Animations:** Level files are `mine_<state>_l1`, `_l2`, `_l3`.

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Armed (button up, faint glow), L1 / L2 / L3 | 6 | 8 | loop | none (symmetric) |
  | Triggered (squeak burst ring over neighboring tiles) | 6 | 12 | once | none (symmetric) |
  | Recharging (button slowly rising, dimmed) | 6 | 8 | once, holds last frame | none (symmetric) |
  | Disarmed by raccoon (red off tag) | 4 | 12 | once, holds last frame | none (symmetric) |
  | Destroyed | 8 | 12 | once | none (symmetric) |

- **Prompt:**

  ```text
  A bright squeaky rubber toy ball half buried in the floor, glossy yarn red #D2424F rubber with a mustard #E3B341 stripe and a round cream #F6E7D0 squeaker button on top, a soft rose #E58FA8 glow ring around it, small and round with a slightly goofy face-free surface. Level 1 is a small ball with no extra stripe. View: tactical
  ```

### Feather lure (`lure`)

- **Name:** Feather lure / Momeală cu pene
- **Role:** Holds the first ground mob to step on it for a short while (longer per level), then recharges. Sold in V1. Bosses ignore it; flyers pass over.
- **Silhouette:** A cat-toy wand stuck upright in a cork base, a bunch of feathers dangling, one tile.
- **Colors and materials:** Bright dyed feathers, a bamboo wand, a little bell, cork base.
- **States to show:** Ready (feathers bobbing), distracting (a mob batting at the feathers, hearts or swirls over its head), recharging (feathers drooping), L2 and L3 (more feathers, then a second bell).
- **Facing:** None.
- **Concept image:** none.
- **Sprite:** tactical view; `tile_tall` canvas 128 × 128 px; anchor (64, 96), the tile center; layer `structure`; the batting mob and heart or swirl cues are normal `unit` and `fx` sprites. The shadow ellipse is a separate layer. Level 3 is the maximum.
- **Animations:** Level files are `lure_<state>_l1`, `_l2`, `_l3`.

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Ready (feathers bobbing), L1 / L2 / L3 | 6 | 8 | loop | none (symmetric) |
  | Distracting (feathers flutter; mob batting at them is a separate sprite) | 6 | 12 | loop | none (symmetric) |
  | Recharging (feathers drooping) | 4 | 8 | once, holds last frame | none (symmetric) |
  | Disarmed by raccoon (switched off, red off tag) | 4 | 12 | once, holds last frame | none (symmetric) |
  | Destroyed (wand toppled) | 8 | 12 | once | none (symmetric) |

- **Prompt:**

  ```text
  A cat-toy wand standing upright in a round cork base, a slim bamboo stick topped with a bunch of bright dyed feathers in rose #E58FA8, mustard #E3B341 and sky #8EC3DE dangling on a short string, a little brass bell tied near the top. Level 1 has a modest bunch of feathers and one bell. Light and bouncy, one tile. View: tactical
  ```

### Spring paw (`spring_paw`)

- **Name:** Spring paw / Lăbuță cu arc
- **Role:** Each paw can fling a ground mob back once, including climbers. The default distance is up to 2 tiles along its path, stopping at its first tile. The paw can catch another mob after 80 ticks (15 fewer per level above 1). Sold in V1 only. Bosses and flyers ignore it.
- **Silhouette:** A coiled spring standing upright on a round base with a cartoon cat paw on top, one tile, a little taller than the wrapper.
- **Colors and materials:** Chrome-grey coil (`tin_grey`), a soft rose paw pad (`rose`) on a cream mitten, a mustard (`mustard`) base plate with four rivets.
- **States to show:** Ready (coil compressed, paw resting on top), springing (coil stretched, paw thrust up, a puff under it), recharging (coil sagging, paw drooping), disarmed by a raccoon (coil clamped, red off tag), L2 and L3 (a second coil, then a gold-trimmed base).
- **Facing:** None.
- **Concept image:** none.
- **Sprite:** tactical view; `tile_tall` canvas 128 × 128 px; anchor (64, 96), the tile center; layer `structure`; the flung mob tumbles as a normal `unit` sprite and the puff is an `fx` sprite. The shadow ellipse is a separate layer. Level 3 is the maximum.
- **Animations:** Level files are `spring_paw_<state>_l1`, `_l2`, `_l3`.

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Ready (paw resting, coil quivering), L1 / L2 / L3 | 4 | 6 | loop | none (symmetric) |
  | Springing (coil stretches, paw thrusts up) | 6 | 18 | once, returns to the first frame | none (symmetric) |
  | Recharging (coil sagging, then slowly rising) | 6 | 8 | once, holds last frame | none (symmetric) |
  | Disarmed by raccoon (clamped, red off tag) | 4 | 12 | once, holds last frame | none (symmetric) |
  | Destroyed (coil pops off the base) | 8 | 12 | once | none (symmetric) |

- **Prompt:**

  ```text
  A chunky coiled chrome spring #6F7480 standing upright on a round mustard #E3B341 base plate with four rivets, topped by a big soft cartoon cat paw in a cream mitten with a rose #E58FA8 paw pad, as a boxing-glove-on-a-spring toy. Level 1 has a single coil. Cheerful and bouncy, one tile. View: tactical
  ```

### Suspicious cucumber (`cucumber`)

- **Name:** Suspicious cucumber / Castravete suspect
- **Role:** Scares each ground mob that steps on it, once: the mob walks back along its path for 40 ticks, then resumes forward. It is not used up and has no recharge. Sold in the v1 rules only. Bosses ignore it; flyers pass over; climbers are scared like other mobs.
- **Silhouette:** A single fat cucumber lying across the tile, about the size of a loaf, with a slightly menacing shine.
- **Colors and materials:** Glossy cucumber green (`leaf`) with paler bumps and a darker stripe, a cream stem end, a few tiny water drops.
- **States to show:** Idle (sitting still, a faint glint), scaring (a quick bulge and shine, a "!" burst over the mob), spent for that mob (no change: it keeps working for the next one), disarmed by a raccoon (dull and dry, red off tag), L2 and L3 (a second cucumber behind the first, then three in a pile).
- **Facing:** None.
- **Concept image:** none.
- **Sprite:** tactical view; `tile_tall` canvas 128 × 128 px; anchor (64, 96), the tile center; layer `structure`; the "!" burst is an `fx` sprite and the retreating mob is a normal `unit` sprite. The shadow ellipse is a separate layer. Level 3 is the maximum.
- **Animations:** Level files are `cucumber_<state>_l1`, `_l2`, `_l3`.

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Idle (glint sliding along the skin), L1 / L2 / L3 | 6 | 6 | loop | none (symmetric) |
  | Scaring (bulge, shine flash) | 6 | 16 | once, returns to the first frame | none (symmetric) |
  | Disarmed by raccoon (dull, red off tag) | 4 | 12 | once, holds last frame | none (symmetric) |
  | Destroyed (squashed flat, seeds scatter) | 8 | 12 | once | none (symmetric) |

- **Prompt:**

  ```text
  A single fat glossy cucumber lying across a tile like a suspicious loaf, cucumber green #6E9F5B with paler bumps and a darker lengthwise stripe, a cream stem end, a few tiny water drops, a faint bright glint along its skin. Chunky and slightly smug, one tile. View: tactical
  ```

### Pillow wall (`pillow_wall`)

- **Name:** Pillow wall / Perete de perne
- **Role:** A soft barricade that counts as a wall in every mob's route plan but never seals the path. Ground mobs walk around it when another route exists; when it is the last way through they step onto it, stop while they chew, and after 6 ticks the wall is gone for good. Sold in the v1 rules only. Flyers pass over; bosses ignore it.
- **Silhouette:** Two squashed pillows stacked on one tile, lower than a wall, with a visible dent on top.
- **Colors and materials:** Soft felt-and-cotton pillows in muted cream (`cream`) and dusty blue (`dusty_blue`), a tassel at each corner, a pale stitched seam.
- **States to show:** Idle (still, a gentle breathing puff), chewing (the pillow jiggles, fluff and feathers fly), gone (the pillow deflates into a flat puff of fluff), L2 and L3 (a third and fourth pillow stacked).
- **Facing:** SE and NE, mirrored for SW and NW: the one that spans the lane through its tile, so it blocks the lane the right way on either axis.
- **Concept image:** none.
- **Sprite:** tactical view; `tile_tall` canvas 128 × 128 px; anchor (64, 96), the tile center; layer `structure`; the fluff cloud is an `fx` sprite. Level 3 is the maximum.
- **Animations:** Level files are `pillow_wall_<state>_l1`, `_l2`, `_l3`.

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Idle (gentle puff) L1 / L2 / L3 | 4 | 6 | loop | SE, NE (mirrored) |
  | Chewing (jiggles, fluff flies) | 6 | 14 | loop while a mob chews | SE, NE (mirrored) |
  | Chewed through (deflates to a fluff puff) | 8 | 12 | once | SE, NE (mirrored) |

- **Prompt:**

  ```text
  Two plump squashed pillows stacked on one tile, cream #F0E4C8 and dusty blue #8FA7C4 felt and cotton, a stitched seam, a tassel at each corner and a soft dent on top. Level 1 has two pillows. Cosy and slightly smug, one tile. View: tactical
  ```

### Cardboard tunnel (`tunnel`)

- **Name:** Cardboard tunnel / Tunel de carton
- **Role:** One mouth of a linked pair. Mouths pair in placement order on a floor (first with second, third with fourth). Ground mobs route as if the two mouths were neighbouring tiles: they walk into one and step out of the other. It never blocks the path; an unpaired mouth is an empty tile. Sold in the v1 rules only. Flyers pass over.
- **Silhouette:** The open end of a squashed cardboard box on its side, a half-round arch just taller than a wall, one tile.
- **Colors and materials:** Corrugated cardboard (`cardboard`) with a dark soft hollow inside, a strip of tape across the top, and a small paw-print stamp. A pair shares one tag colour so the player can see which mouths are linked.
- **States to show:** Unpaired (a plain open box end, grey tag), paired (tag coloured to match its partner, a faint warm glow inside), used (a mob ducks in, a puff of dust at the partner), destroyed (the box flattens). One level only.
- **Facing:** SE and NE, mirrored for SW and NW: the one that spans the lane through its tile, so it blocks the lane the right way on either axis.
- **Concept image:** none.
- **Sprite:** tactical view; `tile_tall` canvas 128 × 128 px; anchor (64, 96), the tile center; layer `structure`; the dust puff is an `fx` sprite and the pair tag colour is an overlay.
- **Animations:** Level files are `tunnel_<state>_l1`.

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Idle, unpaired (grey tag) | 1 | 1 | loop | none (symmetric) |
  | Idle, paired (warm glow, coloured tag) | 4 | 6 | loop | SE, NE (mirrored) |
  | Used (mob ducks in, dust puff) | 6 | 14 | once | SE, NE (mirrored) |
  | Destroyed (flattens) | 8 | 12 | once | none (symmetric) |

- **Prompt:**

  ```text
  The open end of a squashed corrugated cardboard box lying on its side as a tunnel, a half-round arch of cardboard #C9A26B with a soft dark hollow inside, a strip of brown tape across the top and a tiny paw-print stamp, a small blank tag hanging on the rim. Cosy and slightly wonky, one tile. View: tactical
  ```

### Toy gate (`gate`)

- **Name:** Toy gate / Poartă de jucărie
- **Role:** A baby-gate style barrier on one tile. Placed closed, it blocks the path like a wall; the player toggles it open or closed in the Conclave (never mid-wave). Open, enemies walk through it. Closing it must leave every entrance a route to the Nap Spot. Sold in the v1 rules only. Climbers cross a closed gate like a wall; flyers pass over.
- **Silhouette:** A short folding fence of three painted slats in a frame on small feet, as high as a wall, one tile. Open it is swung back to one side, flat against the frame.
- **Colors and materials:** Pastel painted wood in butter yellow (`butter`) and mint (`mint`), a round wooden latch knob, felt feet pads.
- **States to show:** Closed (slats across the tile, latch fastened), open (swung aside, latch hanging), opening and closing (a quick swing with a small bounce), destroyed (slats scatter).
- **Facing:** SE and NE, mirrored for SW and NW: the one that spans the lane through its tile, so it blocks the lane the right way on either axis.
- **Concept image:** none.
- **Sprite:** tactical view; `tile_tall` canvas 128 × 128 px; anchor (64, 96), the tile center; layer `structure`. One level.
- **Animations:** Level files are `gate_<state>_l1`.

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Closed (idle) | 1 | 1 | loop | none (symmetric) |
  | Open (idle) | 1 | 1 | loop | none (symmetric) |
  | Opening | 4 | 12 | once, holds last frame | SE, NE (mirrored) |
  | Closing | 4 | 12 | once, holds last frame | SE, NE (mirrored) |
  | Destroyed (slats scatter) | 8 | 12 | once | none (symmetric) |

- **Prompt:**

  ```text
  A short toy baby gate, three pastel painted wooden slats in a frame, butter yellow #F2D98B and mint #A8D5BA, a round wooden latch knob and small felt feet, knee high to a kitten and cosy. Shown closed across one tile. View: tactical
  ```

### Arrow rug (`rug`)

- **Name:** Arrow rug / Covor cu săgeată
- **Role:** A flat floor rug with a big printed arrow, placed on a path tile and set to face up, down, left or right when placed. The first time a ground enemy steps on it, the enemy is carried to the tile beside the rug in the arrow's direction, when that tile is on the enemy's own route (further along it as a shortcut, or back along it). Each rug nudges an enemy once, so it never loops. It never blocks the path. Sold in the v1 rules only. Bosses and flyers ignore it.
- **Silhouette:** A flat tufted rug with an ivory arrow, a navy stitched border and cream fringe. The shop and board share `art/pilot/final/arrow_rug.png`. The board reflects the northeast arrow to match the chosen facing. The placement preview marks the suggested destination in mint and other adjacent lane tiles in gold.
- **Colors and materials:** Woven wool in warm terracotta (`terracotta`) with a cream (`cream`) arrow and a navy (`navy`) border stripe; short fringe in cream.
- **States to show:** Idle (flat, still), nudging (the rug ripples once in the arrow's direction and the enemy slides along), destroyed (the rug rolls up into a tube and vanishes). One level.
- **Facing:** Four grid directions, up, down, left and right, drawn as the four screen diagonals SE, SW, NE and NW. The arrow must read at a glance; SW and NW are mirrors of SE and NE.
- **Concept image:** none.
- **Sprite:** tactical view; `tile` canvas 128 × 64 px; anchor (64, 32), the tile center; layer `floor`; the ripple is an `fx` sprite. One level.
- **Animations:** Level files are `rug_<state>_l1`.

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Idle | 1 | 1 | loop | four (SE, NE; SW, NW mirrored) |
  | Nudging (ripple along the arrow) | 4 | 12 | once | four (SE, NE; SW, NW mirrored) |
  | Destroyed (rolls up) | 6 | 12 | once | four (SE, NE; SW, NW mirrored) |

- **Prompt:**

  ```text
  A flat woven wool floor rug seen from above on one tile, warm terracotta #C8643C with a cream #F0E4C8 arrow printed on it, a navy #2F3E5C border stripe and short cream fringe at the two short ends, cosy and slightly worn. The arrow points to the lower right. View: tactical
  ```

### Scratching post (`scratching_post`)

- **Name:** Scratching post / Stâlp de zgâriat
- **Role:** Stops each ground mob that enters its tile for 20 ticks to scratch and deals it 3 damage, once per mob. It has no recharge. Sold in the v1 rules only. Bosses ignore it; flyers pass over; climbers are stopped like other mobs.
- **Silhouette:** A short sisal-wrapped post on a square carpet base with a small flat top, one tile, shorter than a wall.
- **Colors and materials:** Sisal rope (`sisal`) wound round the post, a carpet-lavender (`carpet_lavender`) base, pale claw marks and loose rope threads.
- **States to show:** Idle (still), scratching (the post shudders, loose threads fly, small scratch lines flash over the mob), disarmed by a raccoon (rope unwound, red off tag), L2 and L3 (a second tier with a hanging toy, then a third tier and a bell).
- **Facing:** None.
- **Concept image:** none.
- **Sprite:** tactical view; `tile_tall` canvas 128 × 128 px; anchor (64, 96), the tile center; layer `structure`; the scratching mob is a normal `unit` sprite and the thread and scratch-line cues are `fx` sprites. The shadow ellipse is a separate layer. Level 3 is the maximum.
- **Animations:** Level files are `scratching_post_<state>_l1`, `_l2`, `_l3`.

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Idle (loose thread swaying), L1 / L2 / L3 | 4 | 6 | loop | none (symmetric) |
  | Scratching (post shudders, threads fly) | 6 | 14 | loop while a mob is held | none (symmetric) |
  | Disarmed by raccoon (unwound, red off tag) | 4 | 12 | once, holds last frame | none (symmetric) |
  | Destroyed (post topples, rope unravels) | 8 | 12 | once | none (symmetric) |

- **Prompt:**

  ```text
  A short chunky scratching post, a thick post wrapped in sisal rope #D6B077 on a square carpet-lavender #B79AC8 base with a small flat top, pale claw scratch marks across the rope and a few loose threads. Level 1 has a single tier. Sturdy and cosy, knee high to a kitten, one tile. View: tactical
  ```

### Cardboard bunker (`bunker`)

- **Name:** Cardboard bunker / Buncăr de carton
- **Role:** A path-blocking structure like a wall: mobs cannot enter its tile and placement that would seal every route is refused. Every crewed weapon within 1 tile keeps its kitten safe from combat injury. Sold in V1 only. Chonkinator can still smash it.
- **Silhouette:** A squat fort made of stacked cardboard boxes with a flap roof and a peeking slit, about knee height to a kitten.
- **Colors and materials:** Cardboard #C99A62 with visible flutes, packing-tape stripes in cream #F6E7D0, a scrap of rose #E58FA8 felt over the slit.
- **States to show:** Standing, sheltering (a soft cream ring on neighboring crewed weapons while it protects a kitten), blocking a route (refused-placement ghost), damaged and destroyed by Chonkinator.
- **Facing:** None.
- **Concept image:** none.
- **Sprite:** tactical view; `tile_tall` canvas 128 × 128 px; anchor (64, 96), the tile center; layer `structure`; the shelter ring is a separate `fx` sprite (128 × 128 px, drawn on `ground_fx`). The shadow ellipse is a separate layer. It has one level.
- **Animations:** Static. Variants: `bunker_single.png`, `bunker_ghost_refused.png` (red outline across the sealed route, `alert` #E2553D, drawn on `ui`). Animated rows:

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Sheltering ring pulse (overlay) | 6 | 8 | loop | none (symmetric) |
  | Chonkinator bumping it (wobble, holds) | 6 | 12 | once | SE, NE (mirrored) |
  | Destroyed (boxes tumble) | 8 | 12 | once | none (symmetric) |

- **Prompt:**

  ```text
  A squat one-tile fort of stacked cardboard boxes with a folded flap roof and a narrow peeking slit, cardboard #C99A62 with visible flutes, cream #F6E7D0 packing-tape stripes across the front, a scrap of rose #E58FA8 felt hanging over the slit, chunky and sturdy with softly rounded edges, about knee height to a kitten. View: tactical
  ```


### Gravity shelf (`shelf`)

- **Name:** Gravity shelf / Raft gravitațional
- **Role:** A trap on a path tile. The first ground mob to step on it drops its load once per wave: every ground mob within 1 tile is stunned for 30 ticks. Bosses and flyers are unaffected; it re-arms next wave. A raccoon disarms it. Sold in V1 only.
- **Silhouette:** A wall shelf tipped over the path, loaded with books and a toppling vase, held up by a thin string.
- **Colors and materials:** Pale wood #E8CBA0, books in yarn red #D2424F and sky #8EC3DE, a mustard #E3B341 vase, a cream string.
- **States to show:** Armed (load wobbling on its string), dropped (string snaps, load thuds down, dust ring over the neighboring tiles), spent (empty shelf lying flat, dimmed until the next wave), disarmed by a raccoon (red "off" tag), destroyed.
- **Facing:** None.
- **Concept image:** none.
- **Sprite:** tactical view; `tile_tall` canvas 128 × 128 px; anchor (64, 96), the tile center; layer `structure`; the dust ring is a separate `fx` sprite (128 × 128 px, drawn on `ground_fx`) and the stunned mobs show stars from normal `fx` sprites. The shadow ellipse is a separate layer. It has one level.
- **Animations:** Static shelf pose variants: `shelf_armed.png`, `shelf_spent.png`. Animated rows:

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Armed (load wobbling) | 6 | 8 | loop | none (symmetric) |
  | Dropped (string snaps, load falls, dust ring) | 8 | 12 | once, holds last frame | none (symmetric) |
  | Disarmed by raccoon (red off tag) | 4 | 12 | once, holds last frame | none (symmetric) |
  | Destroyed | 8 | 12 | once | none (symmetric) |

- **Prompt:**

  ```text
  A small wooden wall shelf in pale wood #E8CBA0 hanging tilted over a floor tile on a thin cream string, loaded with a stack of books in yarn red #D2424F and sky #8EC3DE and a wobbling mustard #E3B341 vase about to slide off, light and precarious, one tile. View: tactical
  ```

## Stations

Stations sit on a floor's exterior attachment slots and produce while waves run; outputs are delivered when the wave settles. A producing station levels up by itself every 4 outputs, up to level 3, and each level makes it work a little faster. Chonkinator can wreck a station on the slot he brushes. Share one level language across all stations: L1 is a single cardboard-and-scrap module, L2 adds a second module or awning, L3 adds a flag, string lights and a brass name plate.

### Kitchen (`kitchen`)

- **Name:** Kitchen / Bucătărie
- **Role:** Makes treats, which are power consumables. Treats also count toward the treat milestones (comfort resets and the first specialist) and unlock the Great Dustball challenge in V1. Starts attached on the first floor. It serves its treats as sushi plates. Outside the v0.1 rules, every 3rd output also serves a sushi food buff, in turn salmon nigiri, tuna maki, tamago, ebi nigiri and unagi roll (see [Sushi food buffs](#sushi-food-buffs)).
- **Silhouette:** A tiny sushi counter on the outside ledge: a wooden bar, a rice cooker, a kitten chef in a headband, a short noren curtain.
- **Colors and materials:** Pale wood counter, white rice, salmon pink and tuna red, nori green-black, an indigo noren with a fish motif.
- **States to show:**
  - L1: a counter with one rice cooker and a single plate.
  - L2: adds a conveyor loop and a second chef seat.
  - L3: adds paper lanterns, a bigger noren and a treat jar shelf.
  - Working (chef slicing, steam), output ready (a sushi plate slides onto the counter edge), destroyed (counter tipped, rice scattered).
- **Facing:** Front-on from outside the tower (single facing toward the camera, no mirroring).
- **Concept image:** `visual-references/02-tower-overview.png`.
- **Sprite:** tower view; `station` canvas 256 × 256 px; anchor (128, 240), bottom-center of the exterior slot ledge; layer active layer (parallax 1.0×) with the shadow ellipse and any output pickups on separate layers. Level 3 is the maximum. Levels: L1 a single cardboard-and-scrap module; L2 adds a second module or awning; L3 adds a flag, string lights and a brass name plate with no readable text. It levels up every 4 outputs, so each tier is a separate sheet set `<id>_<state>_l1`, `_l2`, `_l3`.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Idle, L1 / L2 / L3 | 6 | 8 | loop | front-on (single facing) |
  | Working (production loop) | 8 | 12 | loop | front-on (single facing) |
  | Output ready (sushi plate slides onto the counter edge) | 6 | 12 | once | front-on (single facing) |
  | Sushi buff served (every 3rd output, plate in the buff's rim color) | 6 | 12 | once | front-on (single facing) |
  | Level-up (new module, awning or flag pops in, sparkle) | 8 | 12 | once | front-on (single facing) |
  | Damaged / destroyed by Chonkinator | 8 | 12 | once | front-on (single facing) |

- **Prompt:**

  ```text
  A tiny sushi counter on an outside ledge: a pale wood #E8CBA0 bar, a round white rice cooker with a puff of steam, a small kitten chef in a cream headband behind it, a short indigo noren curtain with a simple fish motif, one plate of salmon pink and tuna red sushi on the counter. Level 1 has one cooker and one plate. Cozy and compact. View: tower
  ```

#### Sushi food buffs

The kitchen's food buffs are a sushi family: salmon nigiri, tuna maki, tamago, ebi nigiri and unagi roll, each with its own entry under [Consumables and effects](#salmon-nigiri-salmon_nigiri). More pieces may follow. Draw them as variations on one shared template so new pieces are cheap to add:

- **Shared plate:** a small round or rectangular plate in the same off-white glaze, with a colored rim band that marks the buff family. The plate is the icon frame for inventory, the shop and the buff timer.
- **Shared base:** the same rice shape (an oval nigiri mound or a round maki slice) drawn once and reused.
- **Variant topping:** only the topping changes (salmon stripe, tuna block, folded tamago with a nori belt, cucumber, roe dots), so each variant is a single layer on top of the shared base.
- **Shared garnish slots:** a fixed spot for a wasabi dab, a ginger curl and a tiny soy dish, which can show tier or strength (one, two or three garnishes).
- **Active cue:** when a sushi buff is in use, a small floating plate icon with a ring timer appears over affected crews, in the plate's rim color.
- **Concept image:** none.
- **Sprite:** UI view for the buff icons, tactical view for the board overlay; `icon` canvas 64 × 64 px (master 256 × 256), anchor center; layer `ui`. The active cue is a separate `fx` overlay (128 × 128 px, anchor (64, 112)) over affected crews. The plate, rice and each topping are separate layers so new pieces are cheap to add.
- **Animations:** Static. Variants: `sushi_plate_base.png`, `salmon_nigiri.png`, `tuna_maki.png`, `tamago.png`, `ebi_nigiri.png`, `unagi_roll.png` (each also with one, two and three garnishes). Animated rows:

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Active cue over affected crews (floating plate with ring timer, rim color) (overlay) | 6 | 8 | loop | front-on (single facing) |
  | Pickup / use (plate pops and sparkles) | 6 | 12 | once | front-on (single facing) |

- **Prompt:**

  ```text
  A small round off-white glazed plate with a thin colored rim band, holding an oval mound of white rice topped with a smooth salmon stripe in salmon pink #E58FA8, a tiny wasabi dab in leaf #6E9F5B green, a ginger curl and a tiny soy dish beside it. Plump, glossy, simplified two-to-three tone shading, clear silhouette that still reads very small. View: UI
  ```

### Cardboard Workshop (`cardboard`)

- **Name:** Cardboard Workshop / Atelier de carton
- **Role:** Makes scrap (used for weapon and trap upgrades and storage upgrades), and every 4th output a relocate consumable and (not in the v0.1 rules) every 5th output a platform consumable. Starts attached on the first floor.
- **Silhouette:** A box fort workshop with a tape-gun crane and a stack of flattened boxes.
- **Colors and materials:** Brown corrugated cardboard, packing tape, a box cutter, marker scribbles.
- **States to show:** L1 a single box with a cut window, L2 a second box stacked with a ramp, L3 a box tower with a tape-roll crane; working (kitten taping), scrap output (a bundle of cardboard scraps), relocate bonus (a box on little wheels rolls out), platform bonus (a flat cardboard deck slides out of a box slot, tape and corner brackets showing), destroyed (boxes flattened).
- **Facing:** Front-on.
- **Concept image:** `visual-references/03-carpenter-atlas.png`.
- **Sprite:** tower view; `station` canvas 256 × 256 px; anchor (128, 240), bottom-center of the exterior slot ledge; layer active layer (parallax 1.0×) with the shadow ellipse and any output pickups on separate layers. Level 3 is the maximum. Levels: L1 a single cardboard-and-scrap module; L2 adds a second module or awning; L3 adds a flag, string lights and a brass name plate with no readable text. It levels up every 4 outputs, so each tier is a separate sheet set `<id>_<state>_l1`, `_l2`, `_l3`.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Idle, L1 / L2 / L3 | 6 | 8 | loop | front-on (single facing) |
  | Working (production loop) | 8 | 12 | loop | front-on (single facing) |
  | Scrap output (bundle of cardboard scraps) | 6 | 12 | once | front-on (single facing) |
  | Relocate bonus (box on little wheels rolls out, every 4th output) | 8 | 12 | once | front-on (single facing) |
  | Platform bonus (flat cardboard deck slides out of a box slot, every 5th output) | 8 | 12 | once | front-on (single facing) |
  | Level-up (new module, awning or flag pops in, sparkle) | 8 | 12 | once | front-on (single facing) |
  | Damaged / destroyed by Chonkinator | 8 | 12 | once | front-on (single facing) |

- **Prompt:**

  ```text
  A small box-fort workshop built of brown corrugated cardboard #C99A62 with a cut-out window, strips of cream packing tape across the seams, marker scribble marks, a stack of flattened boxes leaning at the side and a small tape-roll crane arm on top, a box cutter resting on a ledge. Level 1 is a single box with a cut window. Handmade and cozy. View: tower
  ```

### Toy Workshop (`toy`)

- **Name:** Toy Workshop / Atelier de jucării
- **Role:** Crafts mines that go straight to storage, every 2nd output a slow consumable, and (not in the v0.1 rules) every 4th output a laser pointer and every 5th output a finished weapon, a cannon and a sling in turn (both on the 20th).
- **Silhouette:** A toy chest with its lid open as a workbench, a vice, springs and squeaky parts.
- **Colors and materials:** Painted wooden chest in primary colors, a tin of springs, rubber balls.
- **States to show:** L1 an open chest, L2 a pegboard of tools behind it, L3 a little assembly line of half-made squeaky toys; working (kitten squeezing a squeaker), mine output, slow bonus (a jar of honey-glue), laser pointer bonus (a little pen-shaped pointer pops out of the chest with a red blink), weapon delivery (a crate of finished toy weapons, a toy cannon or a toy sling on top, slides to the ledge), destroyed (chest lid broken).
- **Facing:** Front-on.
- **Concept image:** `visual-references/04-carpenter-hammering.png`.
- **Sprite:** tower view; `station` canvas 256 × 256 px; anchor (128, 240), bottom-center of the exterior slot ledge; layer active layer (parallax 1.0×) with the shadow ellipse and any output pickups on separate layers. Level 3 is the maximum. Levels: L1 a single cardboard-and-scrap module; L2 adds a second module or awning; L3 adds a flag, string lights and a brass name plate with no readable text. It levels up every 4 outputs, so each tier is a separate sheet set `<id>_<state>_l1`, `_l2`, `_l3`.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Idle, L1 / L2 / L3 | 6 | 8 | loop | front-on (single facing) |
  | Working (production loop) | 8 | 12 | loop | front-on (single facing) |
  | Mine output (a finished squeaky toy slides to the ledge) | 6 | 12 | once | front-on (single facing) |
  | Slow bonus (jar of honey-glue appears, every 2nd output) | 6 | 12 | once | front-on (single facing) |
  | Laser pointer bonus (pen-shaped pointer pops out, red blink, every 4th output) | 6 | 12 | once | front-on (single facing) |
  | Weapon delivery (crate of finished toy weapons slides to the ledge, every 5th output, cannon then sling) | 8 | 12 | once | front-on (single facing) |
  | Level-up (new module, awning or flag pops in, sparkle) | 8 | 12 | once | front-on (single facing) |
  | Damaged / destroyed by Chonkinator | 8 | 12 | once | front-on (single facing) |

- **Prompt:**

  ```text
  A painted wooden toy chest with its lid propped open to form a workbench, primary-colored panels in yarn red #D2424F, sky #8EC3DE and mustard #E3B341, a small bench vice clamped to the lid, a tin of coiled springs and a few rubber balls and squeaky toys spilling on top. Level 1 is just the open chest. Chunky and playful. View: tower
  ```

### Kitten Academy (`academy`)

- **Name:** Kitten Academy / Academie
- **Role:** Trains regular rookie kittens, which join the available crew. At level 3, in the current rules, every third recruit it produces is instead a specialist: a copy of a boss specialist already won this run (the next kind in the order they were won), starting as a veteran with the same trick. With no boss specialist won yet the recruit stays a rookie.
- **Silhouette:** A tiny schoolhouse made from a shoebox, a bell tower from a thimble, a blackboard.
- **Colors and materials:** Red-painted shoebox, chalkboard, paper pennants.
- **States to show:** L1 the shoebox with a blackboard, L2 a playground scratching post, L3 a bell tower and a graduation banner, plus the graduation state: a kitten in a tiny mortarboard at the blackboard wearing the mark of the specialist it will teach next (a gold belt for the Heavyweight, a feather duster for the Dust Buster, a cord coil for the Cord Cutter; no mark while none is won); working (a kitten at the blackboard drawing paw diagrams), recruit output (a rookie hops out with a tiny diploma), specialist graduation output (a mortarboard kitten wearing the specialist's mark hops out, L3 only), destroyed.
- **Facing:** Front-on.
- **Concept image:** none.
- **Sprite:** tower view; `station` canvas 256 × 256 px; anchor (128, 240), bottom-center of the exterior slot ledge; layer active layer (parallax 1.0×) with the shadow ellipse and any output pickups on separate layers. Level 3 is the maximum. Levels: L1 a single cardboard-and-scrap module; L2 adds a second module or awning; L3 adds a flag, string lights and a brass name plate with no readable text. It levels up every 4 outputs, so each tier is a separate sheet set `<id>_<state>_l1`, `_l2`, `_l3`. The L3 graduation state is an L3-only sheet set (`academy_graduation_l3`, `academy_graduation_output_l3`) with the specialist's mark as a small separate overlay per specialist (`academy_mark_<specialist>_l3`) on the blackboard kitten's `fx` layer.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Idle, L1 / L2 / L3 | 6 | 8 | loop | front-on (single facing) |
  | Working (production loop) | 8 | 12 | loop | front-on (single facing) |
  | Recruit output (rookie hops out with a tiny diploma) | 8 | 12 | once | front-on (single facing) |
  | Graduation idle (L3 only: mortarboard kitten at the blackboard wearing the next specialist's mark) | 6 | 8 | loop | front-on (single facing) |
  | Specialist graduation output (L3 only: mortarboard kitten in the specialist's mark hops out with a diploma) | 8 | 12 | once | front-on (single facing) |
  | Level-up (new module, awning or flag pops in, sparkle) | 8 | 12 | once | front-on (single facing) |
  | Damaged / destroyed by Chonkinator | 8 | 12 | once | front-on (single facing) |

- **Prompt:**

  ```text
  A tiny schoolhouse made from a red-painted shoebox, a dark green chalkboard fixed to the front, a string of small cream and mustard paper pennants along the roof edge, a thimble-shaped bell tower beside it. Level 1 is the shoebox with a blackboard only; level 3 adds the graduation banner and a small kitten in a paper mortarboard at the blackboard, wearing a tiny mark of the specialist it will teach next. Warm, small and handmade, with a clearly readable schoolhouse silhouette. View: tower
  ```

### Ranger School (`ranger`)

- **Name:** Ranger School / Post de observație
- **Role:** Provides Lookout intel, up to level 2. Level 1 previews the next wave's mob types and rough size; level 2 shows the full spawn schedule. Intel also reveals raid patterns across entrances and Chonkinator's climb route. Outside the v0.1 rules, every 3rd output also serves a catnip scent (see `catnip_scent`).
- **Silhouette:** A lookout perch: a paper-towel tube watchtower with a crow's nest and a spyglass.
- **Colors and materials:** Cardboard tube, a bottle-cap roof, a toy spyglass, a little map pinned on the side.
- **States to show:** L1 a single tube and a lookout kitten, L2 a taller tube with a flag, L3 a second spyglass and a map board; working (kitten scanning), intel output (a rolled map pops out), destroyed.
- **Facing:** Front-on.
- **Concept image:** none.
- **Sprite:** tower view; `station` canvas 256 × 256 px; anchor (128, 240), bottom-center of the exterior slot ledge; layer active layer (parallax 1.0×) with the shadow ellipse and any output pickups on separate layers. The code gives intel a cap of level 2, so the L3 sheet is optional. Levels: L1 a single cardboard-and-scrap module; L2 adds a second module or awning; L3 adds a flag, string lights and a brass name plate with no readable text. It levels up every 4 outputs, so each tier is a separate sheet set `<id>_<state>_l1`, `_l2`, `_l3`.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Idle, L1 / L2 / L3 | 6 | 8 | loop | front-on (single facing) |
  | Working (production loop) | 8 | 12 | loop | front-on (single facing) |
  | Intel output (a rolled map pops out) | 6 | 12 | once | front-on (single facing) |
  | Scanning (kitten with spyglass) | 8 | 8 | loop | front-on (single facing) |
  | Level-up (new module, awning or flag pops in, sparkle) | 8 | 12 | once | front-on (single facing) |
  | Damaged / destroyed by Chonkinator | 8 | 12 | once | front-on (single facing) |

- **Prompt:**

  ```text
  A lookout perch built from a tall cardboard #C99A62 paper-towel tube with a small crow's nest at the top, a bottle-cap roof, a brass toy spyglass pointing outward, a small hand-drawn map pinned to the side with a tack, one small kitten peeking over the rim. Level 1 is a single tube and lookout. Slim and tall. View: tower
  ```

### Infirmary (`infirmary`)

- **Name:** Infirmary / Infirmerie
- **Role:** Halves how long injured kittens take to recover. It produces nothing, so under the current rules it stays at level 1; the L2 and L3 art is optional for a later rule change.
- **Silhouette:** A tissue-box clinic with a cotton-ball roof, a little cot and a first-aid tin.
- **Colors and materials:** White tissue box, a red cross made of tape, cotton balls, bandage rolls.
- **States to show:** Empty, treating (an injured kitten resting on the cot with a bandage and a warm-milk saucer), patient recovered (stretch and hop out), destroyed. Optional L2 a second cot, L3 a heated blanket and a little lamp.
- **Facing:** Front-on.
- **Concept image:** none.
- **Sprite:** tower view; `station` canvas 256 × 256 px; anchor (128, 240), bottom-center of the exterior slot ledge; layer active layer (parallax 1.0×) with the shadow ellipse on a separate layer. It stays at level 1 under the current rules: the optional L2 (second cot) and L3 (heated blanket and lamp) variants are `infirmary_<state>_l2` and `_l3`. It produces nothing, so it has no working, output or level-up rows.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Empty, idle | 6 | 8 | loop | front-on (single facing) |
  | Treating (injured kitten resting on cot with bandage and warm-milk saucer) | 8 | 8 | loop | front-on (single facing) |
  | Patient recovered (stretch and hop out) | 8 | 12 | once | front-on (single facing) |
  | Damaged / destroyed by Chonkinator | 8 | 12 | once | front-on (single facing) |

- **Prompt:**

  ```text
  A small clinic made from a white tissue box with a fluffy cotton-ball roof, a red #D2424F tape cross on the front, a tiny cot with a cream #F6E7D0 blanket inside the open top, a little first-aid tin and rolls of white bandage beside it. Clean, soft and friendly, no medical tools. View: tower
  ```

## Conclave (shop and storage)

### Storage (`storage`)

- **Name:** Storage / Depozit
- **Role:** Holds bought and crafted items until placed. Starts at 8 slots. Three scrap upgrades in Conclave add 2 slots each (3, 5, then 8 scrap), and crafting 12 mines adds 3 free slots.
- **Silhouette:** A cardboard-box shelf unit beside the Conclave table, one cubby per slot.
- **Colors and materials:** Corrugated cardboard, tape, scribbled marker labels.
- **States to show:** Empty, partly filled, full (items spilling over the top, a worried kitten), each upgrade tier adding a taped-on extra box section (tiers 0 to 3), and the milestone bonus as a gift-wrapped box.
- **Facing:** Front-on only.
- **Concept image:** `visual-references/02-tower-overview.png` for the household-scale props.
- **Sprite:** UI; `card` canvas 320 × 200 px; anchor top-left corner; layer `ui`.
- **Animations:**

  Static. Variants: `storage_tier0.png`, `storage_tier1.png`, `storage_tier2.png`, `storage_tier3.png` (one more taped-on section per tier), `storage_empty.png`, `storage_partial.png`.

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Full (items spill over the top, worried kitten) | 4 | 8 | loop | Front-on |
  | Gift-wrapped milestone box (overlay) | 4 | 8 | loop | Front-on |
- **Prompt:**

  ```text
  A tall cardboard-box shelf unit with a grid of open cubbies, each box made of corrugated cardboard with brown packing tape and scribbled marker squiggles on its sides. A few cubbies hold small toys and a yarn ball, one cubby is empty. One extra taped-on box section sits on the right. Warm cardboard and cream tones, chunky and slightly crooked. View: UI
  ```

### Reserved offer (`reservation`)

- **Name:** Reservation / Rezervare
- **Role:** Holds a shop offer for free, at most 2 at a time. An unclaimed reservation lapses when two waves have passed since it was made.
- **Silhouette:** The offer card with a paw-print sticky note on it.
- **Colors and materials:** Paper card, yellow sticky note.
- **States to show:** Fresh (crisp note), one wave left (note curling at the corner), lapsed (note falls off and the card slides away), claimed (card moves into storage).
- **Facing:** Front-on only.
- **Concept image:** none.
- **Sprite:** UI; `card` canvas 320 × 200 px; anchor top-left corner; layer `ui`.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Fresh (crisp note) | 4 | 8 | loop | Front-on |
  | One wave left (note curling) | 4 | 8 | loop | Front-on |
  | Lapsed (note falls off, card slides away) | 6 | 12 | once | Front-on |
  | Claimed (card moves into storage) | 6 | 12 | once | Front-on |
- **Prompt:**

  ```text
  A cream paper offer card with a plain item drawing area, and a small square yellow sticky note stuck to its top-right corner with a rose paw-print drawn on it. The note has a slightly lifted corner and a soft paper shadow. Simple flat shapes, cream and mustard tones, a thin wood-brown card edge. View: UI
  ```

### Sold shop slot (`shop_sold`)

- **Name:** Sold slot / Loc vândut
- **Role:** A shop slot whose offer was bought. It stays empty, keeping its index, until the shop refreshes at the next wave or a reroll (`shop_offers` status `sold`, with no `kind`: the slot no longer remembers what it held). Buying from it again explains that it is empty. In the graphical client the slot keeps its row as a disabled "Bought" button, so the rows below it never move after a purchase. A stored item's button shows its name whole, led by "> " and lit while it is the picked item; its count, price and path tag sit in a side label whose parts each have a tooltip.
- **Silhouette:** The offer card's place on the counter with a "SOLD" paw stamp and an empty price tag; the slot index stays painted on the counter.
- **Colors and materials:** Paper tag, red ink stamp, the counter's wood showing through.
- **States to show:** For sale (card and price in fish), sold (stamp, greyed), refreshed (a new card slides in).
- **Facing:** Front-on only.
- **Concept image:** none.
- **Sprite:** UI; `card` canvas 320 × 200 px; anchor top-left corner; layer `ui`.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | For sale (card and price tag) | 4 | 8 | loop | Front-on |
  | Sold (stamp slams down, card greys) | 6 | 12 | once | Front-on |
  | Refreshed (new card slides in) | 6 | 12 | once | Front-on |
- **Prompt:**

  ```text
  An empty spot on a wooden shop counter where an offer card used to be: bare warm wood, a small blank paper price tag with a little fish-shaped hole punched in it, and a big round red-ink paw stamp pressed slightly crooked across the spot. Muted greyed tones around the stamp, alert red ink, wood brown counter. View: UI
  ```

### Help board (`help`)

- **Name:** Help board / Panou de ajutor
- **Role:** What the `help` command answers: the commands that work in the current phase with their arguments and allowed values, and short notes on floors and floor indexes, cells, station slots, crew, consumables, the comfort item, scrap, the shop and routes, and (round 5) a phase list with one line for every phase, units (tick and step), stations and deliveries, currencies, the wave budget, boss waves and the keys of enemy rows. Always available, also while paused.
- **Silhouette:** A cork board beside the Conclave table with index cards pinned in two columns: commands on the left, concept notes on the right.
- **Colors and materials:** Cork, cream index cards, coloured pins (green for commands usable now).
- **States to show:** Per phase (Conclave, combat, paused, floor choice), a highlighted card when an error points at a command.
- **Facing:** Front-on only.
- **Concept image:** none.
- **Sprite:** UI; `card` canvas 320 × 200 px; anchor top-left corner; layer `ui`.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Commands usable now (green pins pulse) | 4 | 8 | loop | Front-on |
  | Error highlight (one card glows) | 4 | 8 | loop | Front-on |
- **Prompt:**

  ```text
  A cork board with a wooden frame, pinned with two columns of cream index cards. The left cards have green push pins, the right cards have red, blue and mustard pins. Each card shows only small doodle icons: a paw, an arrow, a coin, a key. Slightly overlapping cards, warm cork texture, soft paper shadows. View: UI
  ```

### Explained refusal (`error_hint`)

- **Name:** Refusal note / Notă de refuz
- **Role:** A refused command's message says what to do instead: the phases a command works in, the free station slots (cells −1 to −N) for a station placed on the grid, the stored items when the one named is missing, the crewed kinds when a kitten is assigned to an item without crew, an empty (sold) shop slot versus an index past the end, and a suggestion for an unknown command (such as `use` for `consume`).
- **Silhouette:** A paw-written sticky note that pops up beside the item or cell the command named, with an arrow to where it should go.
- **Colors and materials:** Pale pink sticky note, pencil scribble.
- **States to show:** Appearing, pointing at a slot or cell, dismissed.
- **Facing:** Front-on only.
- **Concept image:** none.
- **Sprite:** UI; `card` canvas 320 × 200 px; anchor top-left corner; layer `ui`.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Appearing (note pops up) | 6 | 12 | once | Front-on |
  | Pointing (arrow wiggles toward target) | 4 | 8 | loop | Front-on |
  | Dismissed (note peels off) | 6 | 12 | once | Front-on |
- **Prompt:**

  ```text
  A pale pink sticky note with a curled bottom corner and a rough pencil scribble of a curved arrow and a small paw print, as if drawn by a cat. The note looks stuck on at a slight tilt, with a faint paper shadow beneath. Soft rose pink and cream tones, simple flat shapes. View: UI
  ```

### Floor choice hints (`floor_choice_hint`)

- **Name:** Floor choice card / Fișa variantei de etaj
- **Role:** Each offered floor shows its entrances and flank entrances, the shortest enemy path, its buildable cells and station slots, and a difficulty compared with the other choices (a shorter path is harder). A note explains goal, entries and flanks.
- **Silhouette:** Three blueprint cards side by side, each with a mini map, arrows for the entrances and a difficulty paw meter.
- **Colors and materials:** Blueprint blue paper, white chalk lines, a red pin on the Nap Spot.
- **States to show:** Easier, average, harder; selected.
- **Facing:** Front-on only.
- **Concept image:** none.
- **Sprite:** UI; `card` canvas 320 × 200 px; anchor top-left corner (one card; three side by side form the choice row); layer `ui`.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Easier | 4 | 8 | loop | Front-on |
  | Average | 4 | 8 | loop | Front-on |
  | Harder | 4 | 8 | loop | Front-on |
  | Selected (card lifts, red pin bounces) | 4 | 8 | loop | Front-on |
- **Prompt:**

  ```text
  A blueprint card on sky-blue paper with white chalk lines drawing a small floor map: a rectangle of dotted grid cells, short arrows entering from the left edge, a winding path line, and a red pin on the goal cell. A row of three small paw prints along the bottom fills in for difficulty. Neat, slightly worn paper edges. View: UI
  ```

### Challenge stakes (`challenge_stakes`)

- **Name:** Challenge stakes / Miza provocării
- **Role:** Each optional challenge states its reward (12, 18 or 24 fish from the definitions) and its risk: comfort lost if the boss leaks, fish the Squirrel Kingpin steals, the Dustball's fragments, the Kingpin's escort and the Moth Queen's hatchlings.
- **Silhouette:** A wanted poster for the boss with the reward in fish at the bottom and the risk in small print.
- **Colors and materials:** Aged paper, red wax seal, fish-shaped coin stack.
- **States to show:** Locked, available, accepted, won, lost.
- **Facing:** Front-on only.
- **Concept image:** none.
- **Sprite:** UI; `card` canvas 320 × 200 px; anchor top-left corner; layer `ui`.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Locked (chain across the card) | 4 | 8 | loop | Front-on |
  | Available (wax seal glints) | 4 | 8 | loop | Front-on |
  | Accepted (seal pressed) | 6 | 12 | once | Front-on |
  | Won (coins spill) | 6 | 12 | once | Front-on |
  | Lost (card curls and fades) | 6 | 12 | once | Front-on |
- **Prompt:**

  ```text
  An aged yellowed wanted-poster card with a torn corner and four pins. A cartoon silhouette portrait of a mischievous round creature fills the middle, a red wax seal sits at the lower left, and a small stack of mustard fish-shaped coins sits at the bottom. Plain scribbled lines stand in for any small print. View: UI
  ```

## Rewards

### Treat milestone (`comfort_milestone`)

- **Name:** Treat milestone / Prag de gustări
- **Role:** Total treats from Kitchens reaching 8, 20, 40, 70, 108, 154 and onward (each gap 8 larger) awards a comfort reset. The first (8) also recruits a specialist kitten.
- **Silhouette:** A treat jar on the Kitchen counter with a fill line; a milestone pops a ribbon on the jar.
- **Colors and materials:** Glass jar, golden fish-shaped treats, red ribbon.
- **States to show:** Filling toward the next line, milestone reached (jar glows, ribbon pops, a cushion-fluff "comfort reset" token drops out), first milestone variant with a specialist kitten hopping out of the jar.
- **Facing:** Front-on only.
- **Concept image:** none.
- **Sprite:** UI; `card` canvas 320 × 200 px; anchor top-left corner; layer `ui`.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Filling toward the next line | 4 | 8 | loop | Front-on |
  | Milestone reached (jar glows, ribbon pops, cushion token drops) | 6 | 12 | once | Front-on |
  | First milestone (specialist kitten hops out) | 6 | 12 | once | Front-on |
- **Prompt:**

  ```text
  A round glass treat jar with a cork lid, filled partway with golden fish-shaped treats. A single painted fill line marks the jar's side. A red ribbon bow rests on the lid, ready to pop. A tiny cream cushion token sits beside the jar. Glossy glass highlights on the upper left, warm mustard and yarn red accents. View: UI
  ```

## Consumables and effects

Consumables sit in their own stock, separate from storage, and are used during combat or between waves. Show each one as an item icon, a use animation and a timer or result cue. A timed buff shows its remaining ticks (`buff_remaining`) next to the tick it ends on.

### Power treat (`power`)

- **Name:** Power treat / Stimulent de putere
- **Role:** Made by the Kitchen. A timed buff that adds damage to every weapon shot while it lasts.
- **Silhouette:** A golden fish-shaped treat on a small plate (the shared sushi plate of the sushi food buffs).
- **Colors and materials:** Golden brown crust, a glossy glaze, sparkles.
- **States to show:** Stock icon, use (each crewed kitten munches a treat, eyes flash), active (a soft golden aura on every weapon and a ring timer), ended (aura fades).
- **Facing:** None.
- **Concept image:** none.
- **Sprite:** UI inventory `icon` 64 × 64 px (master 256 × 256), anchor center, layer `ui`; plus the on-board `fx` (aura 128 × 128 px, anchor tile center, layer `fx`).
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Stock icon (sparkles) | 4 | 8 | loop | Front-on |
  | Use (munch, eyes flash) | 6 | 12 | once | Front-on |
  | Active aura on every weapon (overlay) | 4 | 8 | loop | Front-on |
  | Ended (aura fades) | 6 | 12 | once | Front-on |
- **Prompt:**

  ```text
  A golden-brown fish-shaped treat with a glossy glaze and a few glittering sparkles, resting on a small off-white sushi plate with a thin mustard rim. The crust shows gentle cross-hatch texture. Round, chunky and appetizing, mustard and warm brown tones, a tiny yarn-red heart-shaped glint. View: UI
  ```

### Slow (`slow`)

- **Name:** Slow / Încetinire
- **Role:** Made by the Toy Workshop. A timed buff that halves every enemy's movement speed. Cannot be used on Chonkinator or Vacuum waves.
- **Silhouette:** A small jar of honey-glue with a dipper.
- **Colors and materials:** Amber honey, a glass jar, a gingham lid.
- **States to show:** Stock icon, use (honey drips spread over the floor), active (sticky shine under mobs, slower walk cycles, a ring timer), ended, refused on a boss wave (jar greyed out with a boss icon).
- **Facing:** None.
- **Concept image:** none.
- **Sprite:** UI inventory `icon` 64 × 64 px (master 256 × 256), anchor center, layer `ui`; plus the on-board `fx` (honey spread 128 × 128 px, anchor tile center, layer `ground_fx`).
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Stock icon | 4 | 8 | loop | Front-on |
  | Use (honey drips spread) | 6 | 12 | once | Front-on |
  | Active sticky shine under mobs (overlay) | 4 | 8 | loop | Front-on |
  | Ended | 6 | 12 | once | Front-on |
  | Refused (greyed with boss icon) | 4 | 8 | loop | Front-on |
- **Prompt:**

  ```text
  A small round glass jar of amber honey-glue with a gingham cloth lid tied by string, and a wooden dipper resting against it with a slow golden drip. The glass shows a bright upper-left highlight and the honey glows warm amber. A tiny sticky puddle sits at the base. Sky-blue gingham squares on the lid. View: UI
  ```

### Salmon nigiri (`salmon_nigiri`)

- **Name:** Salmon nigiri / Nigiri cu somon
- **Role:** Served by the Kitchen (not in the v0.1 rules). A timed buff (260 ticks) that lets every weapon target burrowed beetles and lets cannons hit flyers.
- **Silhouette:** The shared sushi template: off-white plate, the oval nigiri rice mound, and a salmon stripe draped over it as the only variant layer.
- **Colors and materials:** A salmon-orange plate rim band; salmon pink with pale fat lines; one wasabi dab in the garnish slot.
- **States to show:** Stock icon, use (each crewed kitten takes a bite and its goggles flip down), active (the floating plate icon with an orange ring timer over every crew; burrowed beetles show a dotted outline through the floor, and cannons tilt up to track moths), ended (goggles flip up, outlines fade).
- **Facing:** None.
- **Concept image:** none.
- **Sprite:** UI inventory `icon` 64 × 64 px (master 256 × 256), anchor center, layer `ui`; plus the on-board `icon` ring overlay above each crew.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Stock icon | 4 | 8 | loop | Front-on |
  | Use (bite, goggles flip down) | 6 | 12 | once | Front-on |
  | Active plate icon with orange ring timer (overlay) | 4 | 8 | loop | Front-on |
  | Burrowed beetle dotted outline (overlay) | 4 | 8 | loop | Front-on |
  | Ended (goggles flip up) | 6 | 12 | once | Front-on |
- **Prompt:**

  ```text
  A salmon nigiri on a small off-white round plate with a salmon-orange rim band: an oval cream rice mound with a pink salmon slice draped over it showing pale fat lines, and one small green wasabi dab beside it. Soft glossy highlights from the upper left, chunky toy proportions. View: UI
  ```

### Tuna maki (`tuna_maki`)

- **Name:** Tuna maki / Maki cu ton
- **Role:** Served by the Kitchen (not in the v0.1 rules). A timed buff (320 ticks) during which raccoons cannot disarm traps, and wrappers slow mobs half as much again (their speed percent is halved, down to the wrapper's floor).
- **Silhouette:** The shared sushi template: off-white plate, the round maki slice with its nori ring, and a red tuna block in the middle as the only variant layer.
- **Colors and materials:** A deep tuna-red plate rim band; ruby tuna, nori green-black; one ginger curl in the garnish slot.
- **States to show:** Stock icon, use (a maki slice rolls onto each trap like a lock), active (the floating plate icon with a red ring timer over each wrapper and mine; traps wear a small nori band, wrappers glisten stickier, a raccoon that tries to disarm one recoils), ended (the bands unwrap).
- **Facing:** None.
- **Concept image:** none.
- **Sprite:** UI inventory `icon` 64 × 64 px (master 256 × 256), anchor center, layer `ui`; plus the on-board `icon` ring overlay above each trap.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Stock icon | 4 | 8 | loop | Front-on |
  | Use (maki slice rolls onto trap) | 6 | 12 | once | Front-on |
  | Active plate icon with red ring timer (overlay) | 4 | 8 | loop | Front-on |
  | Nori band on trap (overlay) | 4 | 8 | loop | Front-on |
  | Ended (band unwraps) | 6 | 12 | once | Front-on |
- **Prompt:**

  ```text
  A single round tuna maki slice on a small off-white plate with a deep tuna-red rim band: a ring of dark green-black nori around white rice, with a ruby-red tuna block in the center. One small pink ginger curl sits beside it. Glossy highlights from the upper left, chunky toy proportions. View: UI
  ```

### Tamago (`tamago`)

- **Name:** Tamago / Tamago
- **Role:** Served by the Kitchen (not in the v0.1 rules). A timed buff (300 ticks) during which settled cushion crawlers drain half as much comfort (at least 1 each time) and squirrel pickpockets steal no fish.
- **Silhouette:** The shared sushi template: off-white plate, the oval nigiri rice mound, and a folded yellow tamago omelette held by a nori belt as the only variant layer.
- **Colors and materials:** A sunny yellow plate rim band; golden omelette layers, a black nori belt; a tiny soy dish in the garnish slot.
- **States to show:** Stock icon, use (a tamago slice lands on the Nap Spot cushion), active (the floating plate icon with a yellow ring timer over the Nap Spot; the comfort drain number under a settled crawler shrinks, and the fish stash wears a little omelette lid), a pickpocket leaving empty-pawed (paws turned out), ended (the lid lifts).
- **Facing:** None.
- **Concept image:** none.
- **Sprite:** UI inventory `icon` 64 × 64 px (master 256 × 256), anchor center, layer `ui`; plus the on-board `icon` ring overlay above the Nap Spot.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Stock icon | 4 | 8 | loop | Front-on |
  | Use (slice lands on cushion) | 6 | 12 | once | Front-on |
  | Active plate icon with yellow ring timer (overlay) | 4 | 8 | loop | Front-on |
  | Omelette lid on fish stash (overlay) | 4 | 8 | loop | Front-on |
  | Ended (lid lifts) | 6 | 12 | once | Front-on |
- **Prompt:**

  ```text
  A tamago nigiri on a small off-white plate with a sunny yellow rim band: an oval cream rice mound topped with a folded golden-yellow layered omelette, held by a thin black nori belt. A tiny soy dish sits beside it. Soft glossy highlights from the upper left, chunky toy proportions. View: UI
  ```

### Ebi nigiri (`ebi_nigiri`)

- **Name:** Ebi nigiri / Nigiri cu creveți
- **Role:** Served by the Kitchen (not in the v0.1 rules), the fourth sushi of its rotation. A timed buff (300 ticks) during which a shielded raccoon's shield wall gives no damage reduction, and dust motes that a dust bunny splits into start with half stamina (rounded down, at least 1).
- **Silhouette:** The shared sushi template: off-white plate, the oval nigiri rice mound, and a curled pink-and-white shrimp tail draped over it as the only variant layer.
- **Colors and materials:** A coral-orange plate rim band; pale peach shrimp with pink stripes, a tiny tail fan; one wasabi dab in the garnish slot.
- **States to show:** Stock icon, use (a shrimp tail flicks at the shield and the shield rim cracks), active (the floating plate icon with a coral ring timer over shielded raccoons, whose shields wear a faint crack overlay; a bunny's dust motes pop out half-size), ended (the cracks fade).
- **Facing:** None.
- **Concept image:** none.
- **Sprite:** UI inventory `icon` 64 × 64 px (master 256 × 256), anchor center, layer `ui`; plus the on-board `icon` ring overlay above affected mobs.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Stock icon | 4 | 8 | loop | Front-on |
  | Use (tail flick) | 6 | 12 | once | Front-on |
  | Active plate icon with coral ring timer (overlay) | 4 | 8 | loop | Front-on |
  | Cracked shield wall (overlay) | 4 | 8 | loop | Front-on |
  | Ended (cracks fade) | 6 | 12 | once | Front-on |
- **Prompt:**

  ```text
  An ebi nigiri on a small off-white plate with a coral-orange rim band: an oval cream rice mound topped with a butterflied pale peach shrimp with pink stripes and a tiny curled tail fan. One small green wasabi dab sits beside it. Soft glossy highlights from the upper left, chunky toy proportions. View: UI
  ```

### Unagi roll (`unagi_roll`)

- **Name:** Unagi roll / Rulou cu anghilă
- **Role:** Served by the Kitchen (not in the v0.1 rules), the fifth sushi of its rotation. A timed buff (300 ticks) during which wind-up mice cannot sprint and curtain geckos cross a wall at 8 times their stride instead of 4 times. Route choice keeps the usual wall weight.
- **Silhouette:** The shared sushi template: off-white plate, the round maki slice with its nori ring, and a glazed eel strip curled on top as the only variant layer.
- **Colors and materials:** A dark teal plate rim band; glossy brown-black eel with a sweet-sauce sheen, nori green-black; a sesame sprinkle and one ginger curl in the garnish slot.
- **States to show:** Stock icon, use (a sticky eel glaze drips from the plate), active (the floating plate icon with a teal ring timer over mice and geckos; mice wear a stuck-key cue on their winding key, geckos on a wall tile show glazed, sticky feet), ended (the glaze dries and flakes off).
- **Facing:** None.
- **Concept image:** none.
- **Sprite:** UI inventory `icon` 64 × 64 px (master 256 × 256), anchor center, layer `ui`; plus the on-board `icon` ring overlay above affected mobs.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Stock icon | 4 | 8 | loop | Front-on |
  | Use (glaze drips) | 6 | 12 | once | Front-on |
  | Active plate icon with teal ring timer (overlay) | 4 | 8 | loop | Front-on |
  | Sticky glaze on feet and winding key (overlay) | 4 | 8 | loop | Front-on |
  | Ended (glaze flakes off) | 6 | 12 | once | Front-on |
- **Prompt:**

  ```text
  A single round unagi maki slice on a small off-white plate with a dark teal rim band: a ring of dark green-black nori around white rice, topped with a curled strip of glossy brown-black grilled eel with a sweet sauce sheen and a pinch of sesame seeds. One small pink ginger curl sits beside it. Glossy highlights from the upper left, chunky toy proportions. View: UI
  ```

### Catnip scent (`catnip_scent`)

- **Name:** Catnip scent / Miros de cătușnică
- **Role:** Made by the Ranger School every 3rd output (not in the v0.1 rules). A timed buff (300 ticks) used in combat: smart-route mobs that arrive weigh wrappers and lures as twice as costly when they pick a route, steering them elsewhere. No route is ever sealed, and mobs already walking keep their path.
- **Silhouette:** A small cloth sachet tied with string, a leafy catnip sprig poking out, with a few curling scent wisps above it.
- **Colors and materials:** Burlap-beige sachet, sage-green catnip leaves with tiny lavender flowers, pale green-gold scent wisps; a woven string tie.
- **States to show:** Stock icon (the sachet with one wisp), use (a kitten shakes the sachet toward the entrance), active (the floating icon with a sage-green ring timer; green wisps drift over each wrapper and lure, whose pawprint-warning cue glows, and smart-route mobs lean away from them), ended (the wisps thin out and vanish).
- **Facing:** None.
- **Concept image:** none.
- **Sprite:** UI inventory `icon` 64 × 64 px (master 256 × 256), anchor center, layer `ui`; plus the on-board `icon` ring overlay and the `fx` wisps (128 × 128 px, anchor (64, 112)) over each wrapper and lure.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Stock icon | 4 | 8 | loop | Front-on |
  | Use (sachet shake) | 6 | 12 | once | Front-on |
  | Active icon with sage-green ring timer (overlay) | 4 | 8 | loop | Front-on |
  | Scent wisps over wrappers and lures (overlay) | 6 | 8 | loop | Front-on |
  | Ended (wisps vanish) | 6 | 12 | once | Front-on |
- **Prompt:**

  ```text
  A small burlap-beige cloth sachet tied at the neck with woven string, a sprig of sage-green catnip leaves with tiny lavender flowers poking out, and two curling pale green-gold scent wisps rising above it. Soft glossy highlights from the upper left, chunky toy proportions. View: UI
  ```

### Laser pointer (`laser_pointer`)

- **Name:** Laser pointer / Indicator laser
- **Role:** Made by the Toy Workshop every 4th output (not in the v0.1 rules). Used in combat while Chonkinator is on the board: he chases the red dot for 60 ticks, neither climbing nor colliding with structures (and not napping if he occupies the Nap Spot), and loses 30 stamina. It is refused and kept when Chonkinator is not on the board, and while he is still chasing a dot.
- **Silhouette:** A stubby pen-shaped pointer with a clip and one big button, a small cone of light at the tip.
- **Colors and materials:** Brushed silver body with a red button and a red lens; slightly chewed clip.
- **States to show:**
  - Stock icon (the pointer with a tiny red sparkle), greyed out with a "no Chonkinator" cue when refused.
  - Use: a kitten clicks the button from behind the nearest structure.
  - **The red dot** — A glowing red point hops back and forth at the cat’s feet over the 60-tick chase. The shelf shows the time remaining.
  - Active on a second press: the button flashes but nothing happens (the refused cue).
  - Ended: the dot blinks out with a tiny "pop"; Chonkinator stares at the empty spot.
- **Facing:** None.
- **Concept image:** none.
- **Sprite:** UI inventory `icon` 64 × 64 px (master 256 × 256), anchor center, layer `ui`; plus the on-board `fx` (red dot 128 × 128 px, anchor tile center, layer `fx`).
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Stock icon (red sparkle) | 4 | 8 | loop | Front-on |
  | Use (button click) | 6 | 12 | once | Front-on |
  | Red dot hopping with ring timer (overlay) | 4 | 8 | loop | Front-on |
  | Refused (greyed, no-boss cue) | 4 | 8 | loop | Front-on |
  | Ended (dot pops) | 6 | 12 | once | Front-on |
- **Prompt:**

  ```text
  A stubby brushed-silver laser pointer pen with a clip that has tiny chew marks, one big round red button on top, and a red glass lens at the tip emitting a small cone of soft red light. A tiny red sparkle floats near the tip. Chunky toy proportions, silver and bright red. View: UI
  ```

### Comfort reset (`comfort`)

- **Name:** Comfort reset / Refacerea confortului
- **Role:** Earned from treat milestones. Refills comfort to full; it cannot be used while comfort is already full or already gone.
- **Silhouette:** A fresh fluffy cushion token.
- **Colors and materials:** Cream fleece, a stitched heart, cushion fluff.
- **States to show:** Stock icon, use (the cushion flies into the Nap Spot, the bed plumps up, the comfort meter fills), unavailable (greyed when comfort is full or zero).
- **Facing:** None.
- **Concept image:** none.
- **Sprite:** UI inventory `icon` 64 × 64 px (master 256 × 256), anchor center, layer `ui`; plus the on-board `fx` (cushion fluff burst 128 × 128 px, anchor tile center, layer `fx`).
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Stock icon | 4 | 8 | loop | Front-on |
  | Use (cushion flies to Nap Spot) | 6 | 12 | once | Front-on |
  | Unavailable (greyed) | 4 | 8 | loop | Front-on |
- **Prompt:**

  ```text
  A fresh fluffy square cushion token in cream fleece with a rose stitched heart in the middle, puffed up with a few tufts of cushion fluff drifting off the corners. Soft rounded edges, gentle pillow wrinkles, cream and rose tones with a thin darker cream rim. View: UI
  ```

### Relocate (`relocate`)

- **Name:** Relocate / Relocare
- **Role:** Made by the Cardboard Workshop. Moves one placed element to another cell on the same floor, keeping its level and crew.
- **Silhouette:** A small cardboard dolly on wheels.
- **Colors and materials:** Cardboard, bottle-cap wheels, a string handle.
- **States to show:** Stock icon, pick-up (two kittens lift the element onto the dolly), ghost preview at the target cell (green if valid, red if it would seal a route), set-down (dust puff).
- **Facing:** None.
- **Concept image:** none.
- **Sprite:** UI inventory `icon` 64 × 64 px (master 256 × 256), anchor center, layer `ui`; plus the on-board `fx` (dust puff 128 × 128 px, anchor tile center, layer `fx`).
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Stock icon | 4 | 8 | loop | Front-on |
  | Pick-up (two kittens lift) | 6 | 12 | once | Front-on |
  | Ghost preview at target (green or red tint, overlay) | 4 | 8 | loop | Front-on |
  | Set-down (dust puff) | 6 | 12 | once | Front-on |
- **Prompt:**

  ```text
  A small cardboard hand-truck dolly: a flat cardboard platform with a tall back panel, two bottle-cap wheels, and a loop of string for a handle. Tape patches hold the corners, corrugated edge visible. Cardboard and wood tones with tin-grey bottle caps, chunky and slightly crooked. View: UI
  ```

### Platform (`platform`)

- **Name:** Platform / Platformă
- **Role:** Made by the Cardboard Workshop every 5th output, outside the v0.1 rules (`platforms`). Used in a Conclave on an unbuildable interior cell of a floor (a gap in the build mask, listed as `unbuildable_interior`), it makes that cell buildable for the rest of the run. The cell then takes any placement like the floor around it, and a wall there still cannot seal the last route. It is refused on a buildable cell, off the board, on the perimeter bypass, on an entrance, a window or the Nap Spot, and without one in stock.
- **Silhouette:** A flat rectangular cardboard deck, about one tile in size and a hand's width thick, with a strip of tape across the middle and a small metal bracket on each corner. It reads as a lid-sized panel dropped flush into a gap in the floor.
- **Colors and materials:** Corrugated cardboard `cardboard` with its flutes visible along the edge, cream packing tape, tin-grey corner brackets with tiny brass tacks. Once laid, the top matches the floor tile's `carpet_lavender` or `carpet_beige` pattern with a taped seam around it.
- **States to show:** Stock icon; ghost preview over a chosen gap (green when valid, red when refused); laid (the deck drops into the gap, brackets click, a dust puff); in place (a taped seam outlines the cell, which then looks like any buildable tile).
- **Facing:** None.
- **Concept image:** none.
- **Sprite:** UI inventory `icon` 64 × 64 px (master 256 × 256), anchor center, layer `ui`; plus the on-board `tile` overlay (a 2:1 diamond floor tile, 128 × 64 px, anchor tile center, layer `floor` above the gap) and the dust puff `fx` (128 × 128 px, anchor tile center, layer `fx`).
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Stock icon | 4 | 8 | loop | Front-on |
  | Ghost preview over a gap (green or red tint, overlay) | 4 | 8 | loop | Isometric (single facing) |
  | Laid (deck drops in, brackets click, dust puff) | 8 | 12 | once | Isometric (single facing) |
  | In place (taped seam, static) | 1 | 1 | static | Isometric (single facing) |

- **Prompt:**

  ```text
  A flat rectangular cardboard deck, about the size of a floor tile, in brown corrugated cardboard #C99A62 with flutes visible along its edge, a strip of cream packing tape across the middle and a small tin-grey metal bracket with brass tacks on each corner. Chunky, handmade and slightly crooked, as if cut to fit a gap in the carpet. View: UI
  ```

### Projectiles and hit cues (`projectile`)

- **Name:** Projectiles and hits / Proiectile și lovituri
- **Role:** The readable feedback of combat: which weapon fired, at whom, hit or miss, and the stamina left.
- **Silhouette:** Small, fast, all under a quarter of a tile.
- **Colors and materials:**
  - Cannon: a tumbling yarn ball trailing a thread, arcing.
  - Sling: a pebble or dried bean in a flat fast line.
  - Ballista: a knitting-needle bolt with yarn fletching, straight and heavy.
  - Mine: a squeak ring burst; bouncer: a paw-swipe arc; Chonkinator contact: a "bonk" star.
- **States to show:** In flight, hit (a puff in the target's own material: fluff, tin spark, fur tuft; a number pop for damage), miss (projectile skids past with a small "whiff"), power-buffed shot (golden trail), shield-reduced hit behind a shielded raccoon (a small lid icon and a smaller number), and a flyer hit (shot angled upward, wing dust).
- **Facing:** Aligned to travel.
- **Concept image:** `visual-references/01-tactical-view.png` for readability at board scale.
- **Sprite:** tactical (the `fx` canvas holds every projectile and impact, drawn at 25 percent of the canvas); `fx` canvas 128 × 128 px; anchor center of the sprite, rotated to the travel direction; layer `projectile (impacts on `fx`)`.
- **Animations:**

  Static. Variants: `proj_cannon.png`, `proj_sling.png`, `proj_ballista.png`, `impact_puff.png`, `impact_spark.png`, `impact_tuft.png`, `impact_miss.png`, `proj_bonk_star.png`. Animated rows:

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Cannon yarn ball in flight (`cannon_yarn`) | 6 | 12 | loop | Aligned to travel (SE, NE, mirrored) |
  | Sling pebble in flight (`sling_pebble`) | 4 | 12 | loop | Aligned to travel |
  | Ballista needle bolt in flight (`ballista_bolt`) | 4 | 12 | loop | Aligned to travel |
  | Hit puff (fluff, tin spark, fur tuft) | 6 | 12 | once | Front-on |
  | Miss whiff | 4 | 12 | once | Front-on |
  | Mine squeak ring (`mine_ring`) | 6 | 12 | once | Front-on |
  | Bouncer paw-swipe arc (`bouncer_arc`) | 6 | 12 | once | Aligned to swing |
  | Chonkinator bonk star (`bonk_star`) | 6 | 12 | once | Front-on |
  | Power-buffed golden trail (overlay) | 6 | 12 | loop | Aligned to travel |
  | Shield-reduced hit lid icon (overlay) | 4 | 12 | once | Front-on |
- **Prompt:**

  ```text
  A small cluster of toy projectiles arranged as one sprite sheet motif: a red yarn ball trailing a thin thread, a round pebble, a knitting-needle bolt with yarn fletching, and a small cream impact puff with a tiny yellow star. Chunky, soft pre-rendered shapes, bright yarn red, sisal and mustard accents. View: tactical
  ```

## Floor handoff and alerts

### Battle moves down (`battle_moved`)

- **Name:** The battle moves down / Lupta se mută mai jos
- **Role:** After a floor is chosen, announces that the new floor is now the battlefield, that defenses on the older floors are dormant (they wake only when a boss climbs through them, while production keeps running), that comfort is full (it was refilled when the fifth wave ended), how many automatic crews of those floors were released (they are idle) and how many kittens stay posted there by command.
- **Silhouette:** A full-width banner sliding down over the tower stack; a paw-shaped arrow descends from the old live floor to the new one (a top-down tower; the arrow frames are the existing climbing ones, flipped vertically when drawn).
- **Colors and materials:** Warm parchment banner with a yarn-red border; the comfort meter beside it refilling with cushion fluff.
- **States to show:** Banner in, the camera following the arrow down, the conquered floors above dimming to a sleepy blue-grey with "zzz" over their weapons and their station chimneys still puffing, banner out.
- **Facing:** Front-on, over the tower floor stack.
- **Concept image:** `visual-references/02-tower-overview.png` for the stack.
- **Sprite:** UI; `card` canvas 320 × 200 px; anchor top-center; layer `ui (banner)`.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Banner in | 6 | 12 | once | Front-on |
  | Arrow climbs and camera follows | 4 | 8 | loop | Front-on |
  | Lower floors dim with zzz (overlay) | 4 | 8 | loop | Front-on |
  | Banner out | 6 | 12 | once | Front-on |
- **Prompt:**

  ```text
  A wide warm parchment banner with a thick yarn-red stitched border and rolled curled ends, hanging from two small hooks. A paw-shaped cream arrow points upward at its center. Beside it a small meter filling with soft cushion fluff. Gentle cloth folds, parchment cream and yarn red with soft shading. View: UI
  ```

### Active floor marker (`active_floor`)

- **Name:** Active floor / Etajul activ
- **Role:** Shows at all times which floor the fight is on (inspect's `active_floor`, with `active_floor_note`), so a player who missed the banner can still find it. During a floor choice it points at the slot the new floor will fill.
- **Silhouette:** A small flag on the floor's edge with its 1-based number, and a faint index tag (the number commands use) beneath it.
- **Colors and materials:** Yarn-red felt flag on a wooden toothpick; dormant floors carry a grey sleeping-cat tag instead.
- **States to show:** Active, dormant (sleeping-cat tag), next floor during a floor choice (dashed outline flag).
- **Facing:** Side-on at the floor's right edge.
- **Concept image:** none.
- **Sprite:** tower; `icon` canvas 64 × 64 (master 256 × 256) px; anchor bottom-center of the flag pole, on the floor's right edge; layer `ui`.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Active (flag flutters) | 4 | 8 | loop | Front-on |
  | Dormant (sleeping-cat tag sways) | 4 | 8 | loop | Front-on |
  | Next floor (dashed outline flag, overlay) | 4 | 8 | loop | Front-on |
- **Prompt:**

  ```text
  A tiny yarn-red felt pennant flag on a thin wooden toothpick pole, with a small blank cream index tag hanging below it on a string. The felt shows soft fuzzy texture and a gently waving shape, thin stitched edge. Warm red, wood and cream tones, delicate but readable at small size. View: tower
  ```

### Crew warnings (`floor_undefended`, `weapons_unmanned`, `weapon_unmanned`)

- **Name:** Crew warning / Avertisment pentru echipaj
- **Role:** At `start_wave`, warns that the active floor has no crewed weapon able to fire, and lists its weapons without a kitten together with the idle kittens and those still crewing dormant floors. Mid-wave, flags a weapon left without crew by an injury. Warnings never block the wave.
- **Silhouette:** An amber exclamation tag on each uncrewed weapon (an empty seat cushion where the kitten sits), and a short toast at the screen edge.
- **Colors and materials:** Amber and cream; the empty seat is a flattened cushion.
- **States to show:** Floor undefended (every weapon on the floor tagged, or a tag on the empty floor itself), uncrewed weapon tag, crew lost to an injury (bandage icon over the empty seat), cleared once a kitten sits down.
- **Facing:** Matches the weapon.
- **Concept image:** none.
- **Sprite:** UI; `icon` canvas 64 × 64 (master 256 × 256) px; anchor bottom-center; layer `ui`.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Floor undefended | 4 | 8 | loop | Front-on |
  | Uncrewed weapon tag | 4 | 8 | loop | Front-on |
  | Crew lost to injury (bandage over empty seat) | 6 | 12 | once | Front-on |
  | Cleared (tag pops) | 6 | 12 | once | Front-on |
- **Prompt:**

  ```text
  A small amber exclamation tag shaped like a rounded hanging label with a white exclamation mark, tied by a short string, and below it a flattened empty seat cushion in cream. A tiny bandage patch rests on the cushion. Amber and cream tones, soft glossy highlight, simple strong silhouette. View: UI
  ```

### Crew change notes (`crew_removed`, `placed_without_crew`)

- **Name:** Crew change note / Notă despre echipaj
- **Role:** States that an item lost its kitten by an explicit `assign` with kitten -1, or that a newly placed weapon got no kitten because none is free.
- **Silhouette:** A small toast beside the item: a cushion with the kitten icon lifting off (removed), or an empty cushion (no crew).
- **Colors and materials:** Cream cushion on the amber crew-warning palette.
- **States to show:** Crew removed, placed without crew.
- **Facing:** Matches the item.
- **Concept image:** none.

### Crew assigned note (`crew_assigned`)

- **Name:** Crew assigned / Echipaj repartizat
- **Role:** States that automatic crewing put a kitten on a weapon, naming the kitten, the weapon and floor, and the kitten the weapon had before (if any).
- **Silhouette:** A small toast with the kitten's icon stepping onto the item icon, a faded kitten icon behind it when one left.
- **Colors and materials:** Cream cushion on the amber crew palette.
- **States to show:** Assigned to an empty post, assigned in place of another kitten.
- **Facing:** None (interface overlay).
- **Concept image:** none.

### Crew release note (`crew_released`)

- **Name:** Crew released / Echipaj eliberat
- **Role:** States that a kitten's automatic post on a now-dormant floor ended and the kitten is idle.
- **Silhouette:** A small toast with the kitten's icon stepping off the item icon.
- **Colors and materials:** Cream cushion on the amber crew palette.
- **States to show:** One toast per released kitten.
- **Facing:** None (interface overlay).
- **Concept image:** none.

### Crew move and promotion notes (`crew_moved`, `kitten_promoted`)

- **Name:** Crew move note / Notă despre mutarea echipajului
- **Role:** States that automatic crewing took a kitten from a weapon on an older floor to a weapon on a newer one (naming both weapons and floors), or that a kitten reached veteran experience.
- **Silhouette:** A small toast with the kitten's icon between two item icons joined by an arrow; for a promotion, the kitten icon with a small star pip.
- **Colors and materials:** Cream cushion on the amber crew palette, a gold star pip for the promotion.
- **States to show:** Crew moved, kitten promoted.
- **Facing:** None (interface overlay).
- **Concept image:** none.

### Recent events strip (`recent_events`)

- **Name:** Recent events / Evenimente recente
- **Role:** A short list under the state view of the latest events (oldest first), so that something that happened between two looks at the state still shows. It repeats events; it holds no state.
- **Silhouette:** A narrow scrolling ticker of one-line notes, each with a tick stamp.
- **Colors and materials:** Cream paper strip with pencil text; the icon of the event's kind at the line start.
- **States to show:** Empty, a few lines, full (oldest line sliding off).
- **Facing:** None (interface overlay).
- **Concept image:** none.

### Boss mechanics card (`boss_mechanics`)

- **Name:** What drains his stamina / Ce îi scade energia
- **Role:** Lists Chonkinator's stamina and each thing that drains it with its amount (each weapon's hit, each structure's collision with a mark for the ones that are destroyed, the Nap Spot interval, the laser pointer), and the resistance under which a structure is destroyed.
- **Silhouette:** A ledger card: the stamina bar on top, one row per drain with its item icon and amount chip.
- **Colors and materials:** Cardboard-brown card, red amount chips for drains, a cracked-icon mark on rows whose structure is destroyed.
- **States to show:** Collapsed (stamina bar only), expanded (all rows).
- **Facing:** Front-on.
- **Concept image:** none.

### Comfort drain list (`comfort_drains`)

- **Name:** What is draining comfort / Ce scade confortul
- **Role:** While a wave runs, lists each settled enemy and the boss napping on the Nap Spot with the comfort it takes and how often.
- **Silhouette:** Small rows under the comfort meter, each with the drainer's portrait and a "-N every T ticks" chip.
- **Colors and materials:** The comfort meter's amber, with dripping drops beside each row.
- **States to show:** No drains (hidden), one drain, several drains.
- **Facing:** None (interface overlay).
- **Concept image:** none.

### Kitten rank and post (`kittens[].rank`, `kittens[].post`)

- **Name:** Kitten card / Fișa pisoiului
- **Role:** Shows whether a kitten is a rookie or a veteran (from its experience), whether it is a regular or a specialist recruit, and the weapon and floor it crews.
- The selected post shows the crew portrait, number, rank and XP. The roster reuses the same portrait for each eligible kitten and shows its breed or specialty.
- Cream felt cards sit on a plum panel. The first free kitten has a gold card. A transfer names the other post and floor.
- The panel shows up to five kittens per page. Longer lists support exact lookup by number. An unavailable number shows a message.
- **Facing:** Front-on.
- **Concept image:** none.

### Boss takes part note (`boss_takes_part`)

- **Name:** Boss on the wave / Bossul din val
- **Role:** When a wave that has a boss starts, a note names the boss and the stamina it starts with.
- **Silhouette:** A banner across the top of the wave counter with the boss's portrait and a stamina chip.
- **Colors and materials:** Dark cardboard banner with a red stamina chip.
- **States to show:** Shown once at the start of the wave, then it collapses into the boss's stamina bar.
- **Facing:** Front-on.
- **Concept image:** none.

### Effect line of a used consumable (`used`)

- **Name:** What it did / Ce a făcut
- **Role:** After a consumable is used, a line states its effect and the tick the effect ends on (power: extra damage; slow: enemy speed; comfort: the new comfort; the food buffs: their changes).
- **Silhouette:** The consumable's icon at the left of a one-line toast, with a small timer ring that empties toward the end tick.
- **Colors and materials:** Cream toast; the ring takes the consumable's own color.
- **States to show:** Active (ring full), ending (ring nearly empty), instant item (no ring).
- **Facing:** None (interface overlay).
- **Concept image:** none.

### Reroll and storage lines (`shop_refreshed`, `storage_expanded`)

- **Name:** Shop and storage notes / Note despre magazin și depozit
- **Role:** A reroll line says how many new offers have the same kind as the offer that was in that slot before; a storage milestone line says how many slots it added and the capacity now.
- **Silhouette:** A one-line toast; for a reroll, small "same" tick marks over the repeated shop slots, and for storage a row of slot icons with the new ones highlighted.
- **Colors and materials:** Cream toast; a soft gold highlight on the repeated slots and on the new storage slots.
- **States to show:** No repeats, some repeats, all repeated; storage gained.
- **Facing:** None (interface overlay).
- **Concept image:** none.

### Alerts strip and shop news (`alerts`, `shop_stocked`)

- **Name:** Right now / Acum
- **Role:** A short strip lists the facts that hold now (comfort under 50, a boss on the board, a boss in this or the next wave, weapons without a healthy crew kitten on the newest floor or on an older floor a boss crosses, consumables in stock), each with its numbers; a one-line shop note lists the new offers when a wave's shop is redrawn. Facts only, no advice.
- **Silhouette:** A row of small icon chips (comfort heart, boss paw, unmanned cannon, the same cannon with a small boss paw for an older floor on the boss's route, consumable bottle) under the comfort meter; the shop note is a toast above the shop counter with the new offer cards fanning out.
- **Colors and materials:** Cream chips; the boss and comfort chips use the `alert` red outline only while their fact holds; the shop toast in cream with a gold edge.
- **States to show:** No alerts (strip hidden), one alert, several alerts, an unmanned weapon on a dormant floor under a boss alert; shop news with all slots new, with a repeated kind.
- **Facing:** None (interface overlay).
- **Concept image:** none.

### Crew count (`crew_summary`)

- **Name:** Crew count / Numărul echipajului
- **Role:** Counts the kittens: in all, at a post (split into the newest floor and the floors below), idle (healthy and without a post) and injured, with a sentence that adds them up.
- **Silhouette:** A row of four small kitten icons with number chips under the crew panel.
- **Colors and materials:** Cream chips; the idle chip in pale blue, the injured chip in warm red.
- **States to show:** All at posts, some idle, some injured.
- **Facing:** None (interface overlay).
- **Concept image:** none.

### Lookout note and choice notes (`preview.lookout_note`, `choices_note`, `buildable_ranges`)

- **Name:** What this shows / Ce arată asta
- **Role:** The wave preview states the lookout level and what each level shows; a floor choice states how its index and number are counted and, for layouts alike in size, lists their buildable cells as ranges.
- **Silhouette:** A small caption under the preview panel and under the floor choice cards; for alike layouts, a mini row-strip of each layout's buildable span.
- **Colors and materials:** Pencil caption on cream paper; the strips in cardboard brown.
- **States to show:** Lookout 0, 1 and 2; floor choice with distinct layouts, with alike layouts.
- **Facing:** Front-on.
- **Concept image:** none.

### Low comfort alert (`comfort_low`)

- **Name:** Low comfort / Confort scăzut
- **Role:** When comfort falls to 40, then 20, during a wave, alerts the player and points at the comfort reset if one is in stock (showing its `use` command), or says there is none.
- **Silhouette:** The comfort meter pulsing beside the Nap Spot; with stock, the comfort reset icon bounces next to it.
- **Colors and materials:** Meter shifting from cream to amber (40) and red (20); the cushion token from the Comfort reset entry.
- **States to show:** Amber warning, red warning, with a stocked comfort reset (icon bouncing, ready to tap), without one (icon greyed out with an empty outline).
- **Facing:** None (interface overlay).
- **Concept image:** none.
- **Sprite:** UI; `icon` canvas 64 × 64 (master 256 × 256) px; anchor center; layer `ui`.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Amber warning | 4 | 8 | loop | Front-on |
  | Red warning | 4 | 8 | loop | Front-on |
  | Reset icon bouncing | 4 | 8 | loop | Front-on |
  | Reset greyed with empty outline | 4 | 8 | loop | Front-on |
- **Prompt:**

  ```text
  A tall rounded comfort gauge with a glass tube border, filled with cream fleece rising to an amber level, and a small rose heart at its base. A soft amber glow surrounds the tube. A tiny fluffy cushion token floats beside it. Clean flat shapes, cream, amber and rose tones. View: UI
  ```

### Stranded defenses note (`floor_choice_note`)

- **Name:** Defenses stay behind / Apărarea rămâne în urmă
- **Role:** Shown on the floor-choice screen before the player commits: choosing a floor moves the battle there for good, and the weapons, traps and crews already placed stay on their floors, dormant, while stations keep producing.
- **Silhouette:** A small note card pinned under the three floor cards, with a sketch of a cannon wearing a sleeping cap on the old floor.
- **Colors and materials:** Pale blue-grey card with yarn-red pin; sleepy "zzz" in pencil.
- **States to show:** Shown while choosing; fades once a floor is chosen and the `battle_moved` banner takes over.
- **Facing:** Front-on, under the floor choice cards.
- **Concept image:** none.
- **Sprite:** UI; `card` canvas 320 × 200 px; anchor top-left corner; layer `ui`.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Shown while choosing | 4 | 8 | loop | Front-on |
  | Fades once a floor is chosen | 6 | 12 | once | Front-on |
- **Prompt:**

  ```text
  A small pale blue-grey note card pinned with a yarn-red pin, showing a pencil sketch of a cannon wearing a little sleeping cap, with soft curvy pencil zzz marks floating above it. Paper corners slightly curled, a faint grey shadow. Blue-grey paper, yarn-red pin, gentle pencil lines. View: UI
  ```

### Station info card (`item_info`)

- **Name:** What this station does / Ce face stația
- **Role:** Hover or tap card for each station (kitchen, cardboard workshop, toy workshop, academy, ranger, infirmary) that says what it makes, how often, and why it matters (power, scrap, mines and slow, new kittens, lookout intel, faster recovery). The ranger's card also says it goes in a station slot (cells −1 to −N), never on the grid.
- **Silhouette:** A recipe-card shape with the station's icon at top left and its output icon at the right, joined by a dotted conveyor line.
- **Colors and materials:** Cardboard-brown card, the output icon in the output's own color.
- **States to show:** Collapsed (icon and name), expanded (full text), next delivery progress bar.
- **Facing:** Front-on.
- **Concept image:** none.
- **Sprite:** UI; `card` canvas 320 × 200 px; anchor top-left corner; layer `ui`.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Collapsed (icon and name) | 4 | 8 | loop | Front-on |
  | Expanded (full text area) | 6 | 12 | once | Front-on |
  | Next-delivery progress bar fills | 4 | 8 | loop | Front-on |
- **Prompt:**

  ```text
  A cardboard-brown recipe card with a corrugated top edge. At the upper left sits a small round station emblem, at the right a small output item, joined by a dotted conveyor line with little arrows. A thin empty progress bar runs along the bottom. Cardboard and cream tones, soft rounded corners. View: UI
  ```

### Item info card (`item_info`, weapons, walls and traps)

- **Name:** What this item does / Ce face obiectul
- **Role:** Hover or tap card for every placeable kind the player owns, sees in the shop or has placed that is not a station: cannon, sling, yarn ballista, wall, wrapper, mine, cushion bouncer and feather lure. It states the numbers from the definitions (damage, range, firing interval, crew, what it hits, flyers) and says the item cannot move between floors.
- **Silhouette:** The recipe-card shape of the station info card, with the item's icon at top left and a small row of stat chips (damage, range, interval, kitten seat) along the bottom.
- **Colors and materials:** Cardboard-brown card; weapon chips in yarn-red, trap chips in amber, the wall chip in plain wood.
- **States to show:** Collapsed (icon and name), expanded (full text and chips), a flyer-hit chip lit for slings and yarn ballistas.
- **Facing:** Front-on.
- **Concept image:** none.

### First appearance note (`enemy_debut`)

- **Name:** New visitor / Un oaspete nou
- **Role:** When an enemy kind takes part in a wave for the first time, a card names it and states what it can do (route, armor, abilities, theft, splitting), so no kind has to be learned by losing to it.
- **Silhouette:** A polaroid-style card with the new enemy's portrait pinned to the top of the wave banner.
- **Colors and materials:** Cream card with a pencil caption; a small star sticker in the corner.
- **States to show:** Shown once per kind at the start of the wave; collapses to the star sticker on the enemy's preview entry afterwards.
- **Facing:** Front-on.
- **Concept image:** none.

### Run lost note (`run_lost`)

- **Name:** The nap is over / Somnul s-a terminat
- **Role:** When comfort reaches 0, a card states the wave and what took the last comfort: an enemy kind that reached the Nap Spot, one settled on it, or a boss occupying it.
- **Silhouette:** A tipped-over cushion with a small name tag of the enemy kind tucked beside it.
- **Colors and materials:** Muted grey felt with a pencil caption; the tag uses the enemy's own color.
- **States to show:** One state per cause (arrival, settled, boss) and a plain one when no cause is on the board.
- **Facing:** Front-on.
- **Concept image:** none.

### Pack up (`packed_up`)

- **Name:** Packed up / Strâns în cutie
- **Role:** Shown when `pack_up` moves a weapon or trap from a dormant floor into storage: the item keeps its level, costs scrap (1 at level 1, 2 at level 2, 3 at level 3), and the floor it leaves has less to fight with when a boss climbs through it.
- **Silhouette:** Two small kittens folding a cannon into a cardboard crate and carrying it up a few stairs, a scrap coin tipping into a jar beside them.
- **Colors and materials:** Cardboard brown crate with masking tape and a hand-written level tag, felt kittens, a pencil-drawn empty outline left on the floor.
- **States to show:** Boxing up (the weapon shrinks into the crate, the tag shows its level), carried (the crate bobs up the stairs), stored (the crate drops into a storage slot), left behind (a faint empty outline on the dormant floor).
- **Facing:** Side-on, on the stairs between floors.
- **Concept image:** none.
- **Sprite:** UI; `icon` canvas 64 × 64 (master 256 × 256) px; anchor bottom-center; layer `ui`.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Boxing up | 6 | 12 | once | Side-on |
  | Carried upstairs | 4 | 8 | loop | Side-on |
  | Stored | 6 | 12 | once | Front-on |
  | Left behind (overlay) | 4 | 8 | loop | Front-on |
- **Prompt:**

  ```text
  Two tiny felt kittens in side view carrying a taped-up cardboard crate between them up a short flight of toy stairs, a small hand-written tag on the crate showing a level number, the tip of a yarn cannon barrel poking out of the top. A little jar of scrap coins sits at the stair's foot. Cardboard brown, masking-tape cream, soft felt texture, chunky simple shapes with a bright upper-left highlight. View: side
  ```

### Wave budget note (`preview.budget_note`)

- **Name:** Wave budget / Bugetul valului
- **Role:** Explains the preview's budget number: the wave's total enemy strength, spent per enemy by toughness.
- **Silhouette:** A little stack of coins shaped like dust bunnies beside the preview, taller for bigger budgets.
- **Colors and materials:** Dusty grey coins with a raccoon-striped coin for tough enemies.
- **States to show:** Small, medium and tall stacks.
- **Facing:** Front-on.
- **Concept image:** none.
- **Sprite:** UI; `icon` canvas 64 × 64 (master 256 × 256) px; anchor bottom-center; layer `ui`.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Small stack | 4 | 8 | loop | Front-on |
  | Medium stack | 4 | 8 | loop | Front-on |
  | Tall stack | 4 | 8 | loop | Front-on |
- **Prompt:**

  ```text
  A neat stack of round coins, each coin embossed with a tiny dust-bunny face in dusty grey, with one coin in the stack striped like a raccoon tail in warm grey-brown and black. The stack leans slightly and has a bright upper-left highlight on the top coin. Chunky toy coins, dust grey with a touch of mustard rim. View: UI
  ```

## HUD and resources

Elements the game tracks and prints in its status and preview output that had no art entry. Sizes marked "defined here" are not in the shared size table and are set by this entry. Frame counts, frame rate and play mode follow the animation rules in the production guide.

### Fish (`fish`)

- **Name:** Fish / Pești
- **Role:** The main currency. A new tower starts with 22. It buys shop offers, rerolls (3 fish) and upgrades, comes back as half of everything an item cost (base price and upgrades) when it is demolished, and is paid out as wave and challenge rewards. A Squirrel Kingpin or pickpocket can steal some.
- **Silhouette:** A plump fish-shaped coin, shown singly with a small stack variant for larger totals.
- **Colors and materials:** Mustard (`mustard`) gold with a cream belly, a stitched fin, a glossy rim.
- **States to show:** Resting, gained (a sparkle pop and the number ticks up), spent (the coin hops toward the shop), stolen (the coin is snatched away by a small paw), not enough (the coin wobbles with an `alert` tint).
- **Facing:** Front-on only.
- **Concept image:** none.
- **Sprite:** UI; `icon` canvas 64 × 64 px (master 256 × 256); anchor center; layer `ui`.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Resting | 4 | 8 | loop | Front-on |
  | Gained | 6 | 12 | once | Front-on |
  | Spent | 6 | 12 | once | Front-on |
  | Stolen | 6 | 12 | once | Front-on |
  | Not enough (overlay) | 6 | 12 | once | Front-on |
- **Prompt:**

  ```text
  A plump fish-shaped coin made of glossy mustard gold, with a cream belly, a small stitched tail fin, a round dark-plum eye dot and a gentle highlight on the upper left of the body. The edge has a thin darker gold rim like a toy coin. Chunky, simple and rounded, easy to read at small size. View: UI
  ```

### Scrap (`scrap`)

- **Name:** Scrap / Materiale
- **Role:** The second resource. Only stations make it (the Cardboard Workshop among them). It pays for upgrades past level 2 and for storage expansions, and a shortage is explained even when the fish would be enough.
- **Silhouette:** A small pile of cardboard offcuts with a bottle cap and a button on top.
- **Colors and materials:** Cardboard (`cardboard`) offcuts, a tin-grey (`tin_grey`) bottle cap, a mustard button.
- **States to show:** Resting, gained (the pile grows with a pop), spent (pieces fly to the item), short (the pile wobbles with an `alert` tint).
- **Facing:** Front-on only.
- **Concept image:** none.
- **Sprite:** UI; `icon` canvas 64 × 64 px (master 256 × 256); anchor center; layer `ui`.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Resting | 4 | 8 | loop | Front-on |
  | Gained | 6 | 12 | once | Front-on |
  | Spent | 6 | 12 | once | Front-on |
  | Short (overlay) | 6 | 12 | once | Front-on |
- **Prompt:**

  ```text
  A small heap of torn corrugated cardboard scraps in warm cardboard brown, a tin-grey crimped bottle cap leaning on the side, and a mustard button on top. Flaps and flutes show clearly at the torn edges. Chunky handmade pile with a clear triangular silhouette, soft highlights from the upper left. View: UI
  ```

### Treat counter (`treats`)

- **Name:** Treat counter / Contor de gustări
- **Role:** Shows the total treats the Kitchens have made, the next treat milestone (8, 20, 40, 70 and onward) and whether the challenge bosses are unlocked by it.
- **Silhouette:** A small treat jar badge with a thin fill line, a round number slot beside it and tick marks for the next milestone.
- **Colors and materials:** Glass, golden fish-shaped treats (`mustard`), a red (`yarn_red`) ribbon at the milestone mark.
- **States to show:** Filling, milestone reached (ribbon pops, jar glows), challenge unlocked (a small wax seal glints).
- **Facing:** Front-on only.
- **Concept image:** none.
- **Sprite:** UI; `icon` canvas 64 × 64 px (master 256 × 256); anchor center; layer `ui`.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Filling | 4 | 8 | loop | Front-on |
  | Milestone reached | 6 | 12 | once | Front-on |
  | Challenge unlocked (overlay) | 4 | 8 | loop | Front-on |
- **Prompt:**

  ```text
  A small round glass treat jar with a cork lid, half filled with golden fish-shaped treats, a thin painted fill line across the glass and a red ribbon bow hanging at the neck. A tiny red wax seal sits on the front. Bright glass highlight on the upper left, mustard and yarn red accents. View: UI
  ```

### Comfort meter (`comfort_meter`)

- **Name:** Comfort meter / Indicatorul de confort
- **Role:** Shows comfort from 0 to 100 beside the Nap Spot. At 0 the run is lost. It warns at 40 and 20, refills on each new floor, and a comfort reset refills it to 100.
- **Silhouette:** A tall rounded gauge with a glass tube and a rose heart cap at the bottom.
- **Colors and materials:** Cream fleece fill (`cream`) that shifts to amber and `alert` red as it falls, a `rose` heart, glass.
- **States to show:** Full, draining (fill sinks with small fluff flakes), amber warning (40), red warning (20), refilling (fluff puffs up), empty.
- **Facing:** Front-on only.
- **Concept image:** none.
- **Sprite:** UI; vertical bar canvas 64 × 192 px (size defined here); anchor bottom-center; layer `ui`.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Full | 4 | 8 | loop | Front-on |
  | Draining | 4 | 8 | loop | Front-on |
  | Amber warning (pulse) | 4 | 8 | loop | Front-on |
  | Red warning (pulse) | 4 | 8 | loop | Front-on |
  | Refilling | 6 | 12 | once | Front-on |
  | Empty | 4 | 8 | loop | Front-on |
- **Prompt:**

  ```text
  A tall slim glass tube gauge with rounded caps, standing upright, filled to the top with soft cream fleece that has fluffy cloud-like wisps on its surface. A small rose pink stitched heart sits on the base cap. Evenly spaced tick marks run down the left side. Glass highlight on the upper left, cream and rose tones. View: UI
  ```

### Mob stamina bar (`stamina_bar`)

- **Name:** Stamina bar / Bara de energie
- **Role:** Floats over each enemy and boss, showing its stamina (hit points) as shots land. Bosses show a wider bar (Chonkinator 2200, the Vacuum 5700 at full stamina in the standard rules).
- **Silhouette:** A thin rounded pill bar with a small paw cap at the left end.
- **Colors and materials:** Cream track, `leaf` green fill that turns mustard then `alert` red when low, a thin dark `ink` edge.
- **States to show:** Full, damaged (fill shrinks, a pale chip trails behind), low (red pulse), boss bar (wider, with notches), laser or distraction drain (a small red dot ticks the bar).
- **Facing:** Front-on, always facing the camera.
- **Concept image:** none.
- **Sprite:** UI; small mob bar on an `icon` canvas 64 × 64 px (the bar fills the middle 48 × 8 px), wide boss bar on a `card` canvas 320 × 200 px (bar 288 × 16 px); anchor bottom-center, placed above the mob's head; layer `ui`.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Full | 4 | 8 | loop | Front-on |
  | Damaged (chip trails) | 6 | 12 | once | Front-on |
  | Low (red pulse) | 4 | 8 | loop | Front-on |
  | Boss bar | 4 | 8 | loop | Front-on |
- **Prompt:**

  ```text
  A thin rounded pill-shaped health bar lying horizontally: a cream track with a soft inner shadow, filled about three quarters with glossy leaf green, a tiny round paw-print cap at the left end, and a thin dark plum edge. Chunky, clean and slightly glossy, simple shapes that read when very small. View: UI
  ```

### Kitten XP pips (`kitten_xp`)

- **Name:** Kitten experience / Experiența pisoiului
- **Role:** Each kitten gains experience by crewing. At 12 experience it becomes a veteran (more damage, better accuracy, a faster interval); specialists start as veterans. The pips sit on the kitten card in the crew list.
- **Silhouette:** A row of 12 small round pips under the kitten's portrait; the twelfth is a star-shaped slot.
- **Colors and materials:** Cream pips that fill with `mustard`, a mustard star at the end, thin `ink` track.
- **States to show:** Rookie (few pips filled), pip gained (the newest pip pops), veteran (all pips full, the star lights, a small ribbon appears), specialist (starts full).
- **Facing:** Front-on only.
- **Concept image:** none.
- **Sprite:** UI; `card` canvas 320 × 200 px (portrait and pips), with a 12-pip strip of 12 × 12 px pips on a 160 × 24 px area; anchor top-left corner; layer `ui`.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Rookie | 4 | 8 | loop | Front-on |
  | Pip gained | 6 | 12 | once | Front-on |
  | Veteran promotion | 6 | 12 | once | Front-on |
  | Veteran (star glints) | 4 | 8 | loop | Front-on |
- **Prompt:**

  ```text
  A horizontal strip of twelve small round pips on a thin cream track: seven are filled with glossy mustard gold, five are hollow cream rings, and the last slot is a small star shape with a gold outline. Neat spacing, soft highlights on the upper left, thin dark plum rim. Simple and clear. View: UI
  ```

### Wave counter (`wave_counter`)

- **Name:** Wave counter / Contorul de valuri
- **Role:** Shows the wave number out of the final wave (15 in the standard rules, 25 in v1, 50 in endurance) and the wave on the current floor out of 5, so the player sees when a new floor choice comes.
- **Silhouette:** A little wooden calendar tag with five paw-print stamps in a row and a larger flag at the end for the final wave.
- **Colors and materials:** Wood (`wood`) tag, cream paper, `yarn_red` flag, rose paw stamps.
- **States to show:** Between waves (current stamp outlined), wave running (stamp pulses), wave cleared (stamp fills), floor complete (all five filled, a floor flag waves), final wave (flag turns red).
- **Facing:** Front-on only.
- **Concept image:** none.
- **Sprite:** UI; `card` canvas 320 × 200 px (the tag uses the top 320 × 64 px); anchor top-left corner; layer `ui`.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Between waves | 4 | 8 | loop | Front-on |
  | Wave running (pulse) | 4 | 8 | loop | Front-on |
  | Wave cleared | 6 | 12 | once | Front-on |
  | Floor complete | 6 | 12 | once | Front-on |
  | Final wave (flag waves) | 4 | 8 | loop | Front-on |
- **Prompt:**

  ```text
  A small wooden tag shaped like a short flag board, with a cream paper strip across it holding a row of five round paw-print stamps in rose pink, three filled and two outlined. A tiny yarn-red triangular flag stands at the right end. Warm wood grain, soft shadows, rounded corners. View: UI
  ```

### Wave preview panel (`wave_preview`)

- **Name:** Wave preview / Previzualizarea valului
- **Role:** What the Conclave shows about the coming wave. Without a ranger it gives only the budget. A level 1 lookout adds a count range (a band of five) and the enemy types. A level 2 lookout adds the exact count, the spawn schedule with times and entrances, the route and each enemy's abilities. Boss waves name the boss and its mechanics; with a ranger they also list, per floor, the player's structures on the boss's path (`route_structures`: id, kind, cell, level, resistance, whether it is destroyed on contact), shown as small pins on those cells.
- **Silhouette:** A tall paper pad pinned beside the shop: a budget coin stack on top, a row of small mob portraits, and a ruled list of spawn lines with tiny entrance arrows.
- **Colors and materials:** Cream paper, `sky` blue lookout ribbon, `dust_grey` mob silhouettes that turn into portraits as lookout rises, `alert` boss header.
- **States to show:** No lookout (budget only, the rest shown as grey silhouettes), lookout 1 (count range and types), lookout 2 (full schedule and route), boss wave (red header), optional challenge boss added.
- **Facing:** Front-on only.
- **Concept image:** none.
- **Sprite:** UI; tall panel of two stacked `card` canvases, 320 × 400 px (size defined here); anchor top-left corner; layer `ui`.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | No lookout (silhouettes) | 4 | 8 | loop | Front-on |
  | Lookout 1 | 4 | 8 | loop | Front-on |
  | Lookout 2 | 4 | 8 | loop | Front-on |
  | Boss wave header (pulse) | 4 | 8 | loop | Front-on |
- **Prompt:**

  ```text
  A cream paper pad hanging on a small wooden clip, with a lined sheet showing three rows: a small stack of dusty grey coins, a row of three round chibi creature silhouettes in grey, and a list of short lines each with a tiny arrow. A sky-blue ribbon bookmark hangs from the top. Soft paper shadows, cream and blue tones. View: UI
  ```

### Conclave screen (`conclave_screen`)

- **Name:** Conclave screen / Ecranul Consfătuirii
- **Role:** The between-wave layout: the shop shelf with its 4 numbered offer slots and the reroll button (3 fish), the reserved row (2 places), storage, the wave preview, the fish, scrap and treat counters, the help board and the start-wave button. Everything the player does between waves sits on this one table.
- **Silhouette:** A cozy wooden counter in front of a cork wall: a shelf of four slots on the left, a smaller reserved shelf below it, storage boxes to the right, the preview pad on the wall, and a big start bell at the center.
- **Colors and materials:** Wood (`wood`) counter and shelf, cork wall, cream paper, `mustard` brass bell, `rose` ribbon.
- **States to show:** Open (offers sit on the shelf), shopping (hover on a slot lifts the offer), reroll (all offers sweep off and new ones slide in), reserved slot filled, storage full, ready (the start bell wobbles).
- **Facing:** Front-on, fixed camera.
- **Concept image:** none.
- **Sprite:** UI; full-screen layout canvas 1920 × 1080 px (size defined here, a screen-wide layer like `backdrop` at half its size); anchor top-left corner; layer `ui`.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Open | 4 | 8 | loop | Front-on |
  | Hover lifts an offer | 4 | 8 | loop | Front-on |
  | Reroll sweep | 6 | 12 | once | Front-on |
  | Ready (bell wobbles) | 4 | 8 | loop | Front-on |
- **Prompt:**

  ```text
  A cozy wooden shop counter seen from the front: a wooden shelf with four evenly spaced empty slot cubbies on the left, a smaller two-slot shelf below it, a small cork board on the wall, cardboard storage boxes on the right and a brass service bell at the center front. Warm wood, cream and mustard brass tones. View: UI
  ```

### Shop offer card (`shop_offers`)

- **Name:** Shop offer / Oferta din magazin
- **Role:** One of the 4 numbered offers on the shelf: an item, its price in fish and its slot index. Statuses are for sale, reserved and sold (see Sold shop slot). Buying puts the item into storage, reserving holds it for free (2 at a time).
- **Silhouette:** A paper card with the item drawing at the center, a small fish-coin price tag at the bottom and a numbered paw tab at the top.
- **Colors and materials:** Cream paper card, wood edge, `mustard` price coin, `rose` index tab.
- **States to show:** For sale, hovered (card lifts), reserved (sticky note, see Reserved offer), unaffordable (price coin tinted `alert`), bought (card flies into storage).
- **Facing:** Front-on only.
- **Concept image:** none.
- **Sprite:** UI; `card` canvas 320 × 200 px; anchor top-left corner; layer `ui`.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | For sale | 4 | 8 | loop | Front-on |
  | Hovered | 4 | 8 | loop | Front-on |
  | Unaffordable (overlay) | 4 | 8 | loop | Front-on |
  | Bought | 6 | 12 | once | Front-on |
- **Prompt:**

  ```text
  A cream paper offer card with a thin wooden frame, a plain round placeholder badge in the middle where an item picture goes, a small mustard fish-shaped price coin at the bottom, and a rose pink paw-shaped index tab sticking out of the top edge. Soft paper shadow, rounded corners, warm and simple. View: UI
  ```

### Inventory slot (`inventory_slot`)

- **Name:** Inventory slot / Locul din inventar
- **Role:** One storage or consumable stock slot: holds one item or consumable kind with its count. Storage starts with 8 slots and grows by 2 per scrap upgrade. Consumables sit in their own stock, separate from storage.
- **Silhouette:** A square cubby tile with a soft inset and a small count badge in the lower right corner.
- **Colors and materials:** Cardboard (`cardboard`) cubby, cream inset, `rose` count badge.
- **States to show:** Empty, filled (item sits in the cubby), selected (a `leaf` green outline), locked (taped shut, for slots not bought yet), cannot place (an `alert` tint).
- **Facing:** Front-on only.
- **Concept image:** none.
- **Sprite:** UI; `icon` canvas 64 × 64 px (master 256 × 256); anchor center; layer `ui`.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Empty | 4 | 8 | loop | Front-on |
  | Filled | 4 | 8 | loop | Front-on |
  | Selected (pulse) | 4 | 8 | loop | Front-on |
  | Locked | 4 | 8 | loop | Front-on |
  | Cannot place (overlay) | 4 | 8 | loop | Front-on |
- **Prompt:**

  ```text
  A square cardboard cubby tile with a soft inset hollow in cream and a thin corrugated cardboard frame, with a small round rose pink badge in the lower right corner. The inset shows gentle inner shadow on the upper left. Chunky rounded corners, cardboard brown and cream tones, simple and readable at small size. View: UI
  ```

### Time controls (`time_controls`)

- **Name:** Time controls / Controalele timpului
- **Role:** Combat has pause, resume and a real-time speed of 1, 2 or 4 (the `pause`, `resume` and `set_speed` commands). They stay usable while paused. The simulation itself is tick based, so these only change how fast it is played.
- **Silhouette:** A small row of four round wooden buttons: pause, play, double speed and quadruple speed, drawn as shape symbols only.
- **Colors and materials:** Wood (`wood`) buttons, cream symbols, `leaf` green for the active one, `sky` for hover.
- **States to show:** Playing at 1, playing at 2, playing at 4, paused (pause button lit, the play button pulses), disabled outside combat (greyed).
- **Facing:** Front-on only.
- **Concept image:** none.
- **Sprite:** UI; `card` canvas 320 × 200 px (buttons use a 256 × 64 px strip, each button 64 × 64 px); anchor top-left corner; layer `ui`.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Speed 1 | 4 | 8 | loop | Front-on |
  | Speed 2 | 4 | 8 | loop | Front-on |
  | Speed 4 | 4 | 8 | loop | Front-on |
  | Paused (play button pulses) | 4 | 8 | loop | Front-on |
  | Disabled | 4 | 8 | loop | Front-on |
- **Prompt:**

  ```text
  A short row of four round wooden toy buttons, each with a simple cream symbol: two vertical bars, one triangle, two triangles and three triangles. The second button is lit with a soft leaf green glow. Buttons have a glossy top highlight on the upper left, thin darker wood rims and a slightly pressed look. View: UI
  ```

### Help sections (`help_sections`)

- **Name:** Help sections / Secțiunile ajutorului
- **Role:** The short help lists the commands with their arguments and phases and a table of sections with the size of each; choosing a section (commands, concepts, glossary, phases or one concept) shows only that text, and the full help shows all of it.
- **Silhouette:** A small notebook with a row of tabbed dividers down its edge, one open page showing a list of command names.
- **Colors and materials:** Cream paper, `wood` cover, `sky` tabs.
- **States to show:** Short help, one section open, unknown topic (a tab with a question mark and the list of tab names).
- **Facing:** Front-on only.
- **Concept image:** none.

### Injured kitten badge (`injury_badge`)

- **Name:** Injured kitten badge / Insigna pisoiului rănit
- **Role:** When a kitten is injured it leaves its post for 900 ticks (450 with an infirmary) and cannot be assigned. The badge shows the recovery timer on the kitten card and over its empty seat, and announces the return.
- **Silhouette:** A round bandage patch with a ring timer around it, pinned to the kitten's portrait corner.
- **Colors and materials:** Cream bandage (`cream`) with a `rose` cross stitch, a `sky` blue ring timer, a tiny cushion for the empty seat.
- **States to show:** Injured (the ring is full), recovering (the ring drains), almost recovered (the ring blinks), recovered (the bandage peels off and a small heart pops), infirmary speed-up (the ring drains twice as fast).
- **Facing:** Front-on only.
- **Concept image:** none.
- **Sprite:** UI; `icon` canvas 64 × 64 px (master 256 × 256); anchor center; layer `ui`.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Injured (full ring) | 4 | 8 | loop | Front-on |
  | Recovering (ring drains) | 4 | 8 | loop | Front-on |
  | Almost recovered (blink) | 4 | 8 | loop | Front-on |
  | Recovered | 6 | 12 | once | Front-on |
  | Infirmary speed-up (overlay) | 4 | 8 | loop | Front-on |
- **Prompt:**

  ```text
  A round cream bandage patch with a small rose pink stitched cross in the middle and soft stitched edges, surrounded by a sky blue ring timer that is mostly full and open at the top. A tiny dark plum dot marks the ring start. Soft highlight on the upper left, cream, rose and sky tones, strong simple silhouette. View: UI
  ```

### Code-drawn overlays in the graphical client (`game/view/`)

These are drawn in code from the run state, with no generated art. Every element reads state and never changes it.

- **Counters and title:** the fish, scrap, Nap comfort and wave budget (or, during a wave, enemies left) counters are small raised felt plates with a picture each (the fish and scrap sheets, the sleeping cat of the Nap Spot over a comfort bar sunk into the felt, a raccoon for the wave budget and for enemies left; the comfort shows as a number), stacked top left on a desktop and wrapping across the top of a phone (fish, scrap, wave budget, then Nap comfort). "Wave N of M" and the phase in plain words (Build phase, Wave under way, Choose a floor, Defeat: the Nap Spot lost its calm, Victory: the tower held) head the screen as a centred near-white title, with a small bead per wave under it on a desktop (honey beads for waves played, cream beads for waves to come, a white bead in a warm glow for the current one; none past 40 waves). The enemies-left plate adds a note while only the boss is left and it is not on the board. Hovering a plate or the title shows what it means; on a phone, pressing and holding does.
- **Scaling:** a desktop window is laid out at 1470 by 956 logical pixels scaled to fill it, and never below the screen's own scale, so the HUD keeps its size on a Retina display or in a browser.
- **Route dots:** a trail of small blue dots with a white ring along each entrance's shortest enemy route to the Nap Spot, recomputed only when the floor's layout changes.
- **Build tiles:** free build tiles are lit (white, about 20% alpha, 30% while a storage item is picked); tiles that cannot be built on are dimmed with a plum overlay. Picking a consumable that needs a target lights its valid tiles gold. On a floor with lanes nothing is dimmed: a picked item lights only the cells its legal place action lists (pads for a weapon, lanes for a trap or barricade, free lots for a station), and the cream lanes carry the route's paw prints instead of a separate path.
- **Enemy mark and health bar:** a soft red diamond under every enemy, and a thin bar above it that is full at the most hit points seen and shrinks green, then amber, then red. Bosses get a wider bar and their name above the sprite.
- **Wave moments** (board_view): on a desktop, mobs are drawn 1.3 times their sheet size (a repelled mob too; a phone keeps growing them to a readable height instead). As a wave begins (not on a resume), a ribbon of the counters' stitched cream felt (the ui_kit button frame) with a soft drop shadow and warmer swallowtail ends of the same felt folded behind it unrolls just above the board's back corner, clear of the entrances, with "Wave N" in plum between two mustard paws; it holds and fades within 2.2 seconds. Each time an enemy comes through an entrance, the felt in front of it glows amber in three soft rings for 0.7 seconds and a small landing puff bursts there. A yarn ball flies for 0.32 seconds along a low arc with a cream running-stitch trail behind it, shrinking and fading as it lands so the target stays readable; the firing weapon rocks back along its aim and settles over 0.25 seconds with a small puff at its muzzle; where the ball lands a hit puff bursts and the struck mob pops 12 percent larger and flashes cream for 0.22 seconds. All of it is drawn in code from the shot, spawn and phase events and never changes the simulation.
- **Item cards:** hovering a shop, storage or consumable button shows its description as a tooltip, and pressing and holding it for 0.45 seconds opens the same text as a card at the top right without doing the action. Text comes from the sim definitions (weapon reach and damage, station output, trap damage, consumable effects).
- **Hotbar tiles:** each storage item or item to use is a picture in the felt `inventory_slot` cubby (the selected frame while picked) with its name under it (up to two lines) and a rose count badge on its corner (×N), in one row that scrolls sideways when it is wider than the window; a stack that runs out stays greyed at ×0 until the build phase ends, and an item with nowhere to go on the newest floor is tinted. The Shop tile carries the number of offers; in the build phase a Pack up tile (when the rules offer a pack up) and a Challenges tile (when an optional boss can be added) follow it, each with the number of tiles its pop-up holds. The current speed and the view on screen show as pressed and warm. A "new run" button appears in the pop-up after defeat or victory.
- **Floor choice captions:** two large outlined lines under each layout, with the foreground layer hidden so nothing covers them.


- **Landmark captions** (board_view `_caption`): plain outlined "Nap Spot" under the goal (kept at 70% opacity during a wave; the entrance names are hidden then) and "Entrance" (or "Entrances" when a floor has several) under the first entrance. Bosses read "Boss: <name>" above their health bar.

- **Command badges** (hud `_command_icon`): the command buttons (start wave, reroll, pause, resume and the others the actions list offers, upgrade, demolish and new run) carry the badge from `art/export/app/command_icons/cmd_<op>`, scaled to 32 px, beside the text label. The badges are painted in the deck 3 style: the golden cat-face bell on its red rope bow, with one large symbol per command (a crown for Human prestige, a sprout for new run, a bookmark for reserve, two bars for pause, a play triangle for resume), so the picture alone tells the commands apart. The Close button stays text only.

- **Button frames** (hud `_button_frame`): every HUD button is the cream felt frame `ui_button_frame_<state>` from `art/export/app/ui_kit`, cropped to its drawn area and nine-sliced, with dark plum text; the current speed uses the pressed frame. Falls back to the dark flat plate if the art is missing.

- **Use counts and wave budget** (hud): `use` buttons read "use <item> (N left)"; during the build phase the counters add the wave budget: a raccoon, the number and "wave budget". Landmark captions are drawn after all sprites so a boss never hides them.

- **Weapon facing and bases**: weapons turn toward the nearest enemy and, between enemies, toward the first entrance (the sheets' SE and NE rows, mirrored for the west side). Every placed weapon stands on a weapon stand drawn over its pad's cushion (`art/pilot/final/pad_spool.png`: a squat honey-wood cotton reel wound with green yarn, its broad flat top under the weapon's feet with a soft contact shadow), so the pad reads as bearing the toy's weight. No weapon carries a base of its own: the sling's launcher and its bowl of wooden balls stand straight on the stand. In the tower view every floor's production buildings stand in front of the painted tower, and the tower is drawn at its own height (at least 2000 px of art per screen) rather than stretched.

- **Board layout**: a hotbar on a felt plate at the bottom centre holds the Shop tile, storage as tiles (during a wave, the items to use), the start wave (or pause) button and the three speeds; the views are light felt tiles at the top right, the one on screen lit with a coral ring (an open Shop tile gets a gold one). A tile's name wraps to two lines before it is cut. On a desktop the hotbar keeps its width: a wave with nothing to use shows an empty felt shelf beside its controls. The shop, Pack up and Challenges each open as a pop-up standing on the hotbar, as tall as its contents, one at a time; their hotbar tile opens and closes it. A pop-up has a bold heading and its tiles in lines under it: felt cubbies larger than the hotbar's, with the name under each and a small cream price chip straddling its bottom edge (fish for the shop and the challenge reward, scrap for a pack up). The shop's heading carries a Reroll chip with its fish price at the right; the paw on an offer's cubby corner reserves it (softly lit on hover); an offer set aside shows after the offers in the lit cubby with a gold ring, and a tap claims it; a bought offer leaves an empty "Bought" cubby. A pack-up tile carries its floor (F2) as a small marker tucked inside the cubby's corner. A selected item's upgrade, move and demolish buttons sit in the same pop-up as text buttons; in the build phase the other commands (such as expand storage) sit with the shop, elsewhere in the pop-up. A solid felt deck with a visible edge and soft shadow sits under the tiles (on a floor with lanes, the [floor plate](#floor-plate-floor_plate)); the near leaf foreground is off until the layout leaves it room. A window taller than wide is laid out as a phone: its content is scaled to 430 logical pixels wide, the counters wrap across the top, the hotbar spans the bottom with the start button and a line of views and speeds under its tiles, the pop-up stands on it (at most 18 percent of the height, 22 percent on a desktop; past that it stops at its last whole line, never short of its first line of tiles, and scrolls with a cream pill thumb in a faint felt groove), and the board is framed by its width. The debug log stands above the phone panel.

- **Consent card** (`consent_card`): on a release build's first launch, a plum plate centred over a dimmed screen asks whether the game may keep and send a log of the tester's play (what it holds, that it is deleted after 90 days, that F5 changes the answer), with "Yes, share my play" and "No thanks" in the HUD's felt button frames. It covers the game until answered and is never shown again; a debug build shows it with `CAT_TOWER_CONSENT=ask`.

- No haze: nothing is laid over the board for long (no lasting glow, vignette or blurred plate copy; only the brief wave moments above); the room and plate are drawn crisp.

- Three views: the tower overview, the floor view (one floor's production stations on the felt rug, game/view/stations_view.gd) and the wave view (the battle board). Keys 1, 2, 3 or Tab switch between them. On a floor with lanes the floor view and the wave view are one scene on the floor plate: the floor view frames the whole plate with the stations lit, the wave view frames the grid and its entrance arches with them dimmed, and Left and Right page the floor view through the floors.

## Household backdrop

### Decorations and household backdrop (`backdrop`)

The playable room blends `art/pilot/final/room_backdrop.png` into `room_evening.png` over the five floors. Both views follow the camera slightly. The evening image uses the daylight room's framing with warm lamplight, a cat-shaped lamp and window lights. The play area remains clear. The layered artwork below supplies the fallback room.

- **Name:** Household backdrop / Decorul casei
- **Role:** Pure decoration: the living room around the tower that sets the cozy scale. Never interactive, never blocks or hides a game cell.
- **Silhouette:** A wide, slightly blurred room behind and around the tower: a sofa, a bookshelf, a radiator, a rug, a window with plants, a coffee table with a mug.
- **Colors and materials:** Warm late-afternoon light, muted greens, mustard and terracotta textiles, wood. Lower contrast and saturation than the board so mobs and cues stay readable.
- **States to show:** Day (sunbeam across the rug), evening (lamp on), boss waves (the room darkens slightly; the Vacuum's wave adds a socket on the skirting and a cupboard door left open), victory (sunbeam on the Nap Spot), and per-floor decorations visible at the platform edges (a potted plant, a dangling toy, a fairy-light string).
- **Facing:** Front-on, fixed camera.
- **Concept image:** `visual-references/02-tower-overview.png`.
- **Sprite:** UI backdrop (screen-wide, tactical and tower views); `backdrop` canvas 1800 × 1200 px (exported at 2× only); anchor top-left of each layer (layers share one origin); layer `backdrop`.
- **Animations:**

  Static. Parallax layers (each a full 1800 × 1200 transparent PNG at 1×, drawn back to front): `backdrop_wall.png` (wall and window, 0.1×), `backdrop_furniture.png` (sofa, shelf, radiator, table, 0.3×), `backdrop_rug.png` (rug and floor, 0.3×), `backdrop_foreground.png` (plant and dangling toy near the camera, 1.2×), `backdrop_light.png` (sunbeam, lamp glow and darkening overlays, 0.3×). Variants: `backdrop_day.png`, `backdrop_evening.png`, `backdrop_boss.png`, `backdrop_vacuum_extras.png`, `backdrop_victory.png`. Animated rows:

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Day (sunbeam drifts) | 4 | 8 | loop | Front-on, fixed camera |
  | Evening (lamp on) | 4 | 8 | loop | Front-on, fixed camera |
  | Boss wave darkening (overlay) | 6 | 12 | loop | Front-on, fixed camera |
  | Vacuum wave extras (socket, open cupboard) | 4 | 8 | loop | Front-on, fixed camera |
  | Victory (sunbeam on Nap Spot, overlay) | 6 | 12 | loop | Front-on, fixed camera |
  | Per-floor edge decorations (plant, dangling toy, fairy lights) | 4 | 8 | loop | Front-on |
- **Prompt:**

  ```text
  A wide cozy living room seen from the front, slightly blurred and low in contrast: a sofa with mustard and terracotta cushions, a wooden bookshelf, a cast-iron radiator, a round rug, a tall window with potted plants letting in a warm sunbeam, and a coffee table with a mug. Muted greens and wood tones, late afternoon light. View: UI
  ```

## Shared effects

### Mob status and trap cues (`status_fx`)

With at least 12 visitors active, each tile with four or more regular visitors shows a total. A group of four to seven shows two visitors, and a group of eight or more shows one. Bosses always keep their own sprite and health indicator.

- **Name:** Status cues / Semne de stare
- **Role:** The small effects that several entries name as "a normal `fx` sprite" but that have no sheet of their own: what a mob shows when a trap or buff acts on it, and the ground rings traps leave. One shared set, so every mob reacts the same way and no mob needs extra sheets.
- **Silhouette:** Small floating cues over a mob's head (hearts, swirls, a "!" burst, orbiting stars, scratch lines) and flat rings on the ground around a tile.
- **Colors and materials:** Hearts in `rose`; distraction swirls in `cream`; the "!" burst in `mustard` with an `ink` edge; stun stars in `mustard`; scratch lines and the loose thread in `sisal`; the mine blast ring in `yarn_red` and `cream` fluff; the shelf dust ring in `dust_grey` and `cardboard`; the bunker shelter ring in `leaf`; landing and fur puffs in `cream`.
- **States to show:** Distracted (hearts or swirls over a mob batting at a lure, or chasing a laser dot), scared ("!" burst as a mob flinches back from a cucumber), stunned (stars circling a mob's head under a dropped shelf), scratched (scratch lines and a thread wisp at a scratching post), flung (a tumble trail and a landing puff from a spring paw), mine blast ring, shelf dust ring, bunker shelter ring, catnip haze around a mob under the catnip scent.
- **Facing:** Head cues face the camera; ground rings follow the board's isometric angle.
- **Concept image:** none.
- **Sprite:** tactical view; `fx` canvas 128 × 128 px; anchor (64, 64); layer `fx` for head cues (drawn 48 px above the mob's anchor, 96 px for a `large` mob) and `ground_fx` for rings, which are drawn flat on the 2:1 diamond and cover the tile and its neighbours at 1× scale (the engine scales the ring to its radius).
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Distracted hearts and swirls (overlay) | 6 | 8 | loop | Front-on |
  | Scared "!" burst (overlay) | 6 | 12 | once | Front-on |
  | Stunned stars (overlay) | 6 | 12 | loop | Front-on |
  | Scratched lines and thread (overlay) | 6 | 12 | once | Front-on |
  | Flung tumble trail (overlay) | 6 | 12 | once | Aligned to travel |
  | Landing puff (overlay) | 6 | 12 | once | Front-on |
  | Mine blast ring (ground) | 8 | 12 | once | Isometric (single facing) |
  | Shelf dust ring (ground) | 8 | 12 | once | Isometric (single facing) |
  | Bunker shelter ring (ground) | 6 | 8 | loop | Isometric (single facing) |
  | Catnip haze (overlay) | 6 | 8 | loop | Front-on |
- **Prompt:**

  ```text
  A sheet of small cartoon status cues for a cozy toy game, each separate and centered in its own cell: three floating rose pink felt hearts with a cream swirl, a chunky mustard yellow exclamation burst with a dark plum edge, a ring of five little mustard felt stars, three short sisal scratch lines with a loose curling thread, a soft cream dust puff, and a flat isometric ring of red yarn fluff seen from above at a 2:1 angle. Soft clay look, warm light from the upper left, no text, no characters. View: UI
  ```

### Boss and event effects (`event_fx`)

- **Name:** Boss and event effects / Efecte de boss și evenimente
- **Role:** The spectacle effects that the boss, challenge and floor entries name as separate `fx` sprites: the Vacuum's roar and suction, the Roomba's ring light and ram impact, the Moth Queen's cocoon and glitter trail, Chonkinator's floor-shake, the challenge reward and loss puffs, the window entry cue and the "Floor N" banner. They live here so the boss sheets stay small and the effects can be reused.
- **Silhouette:** Rings, streaks, puffs and a banner, sized to the tile or to the boss.
- **Colors and materials:** Vacuum: `sky` sound-wave rings, a cream speech-bubble with a crossed-out music note for muffled weapons, pale airflow lines, `dust_grey` drifting fluff and smoke wisps. Roomba: a ring light in `leaf` (cruising) and `alert` (ramming), `cardboard` rubble with `dust_grey` dust for the ram impact. Moth Queen: a `cream` silk cocoon, `dust_grey` glitter. Chonkinator: `cream` floor-shake rings and orange fur puffs. Challenge: a fish burst in `mustard` (won), a puff with a red `alert` cross (lost). Window: a `sky` draught swirl. Banner: a `cardboard` pennant with a cream panel for the engine's "Floor N" text.
- **States to show:** As listed in the table.
- **Facing:** Front-on, except ground rings and streaks, which follow the board's isometric angle or the direction of travel.
- **Concept image:** none.
- **Sprite:** tactical and tower views; `fx` canvas 128 × 128 px, or `large` 192 × 192 px for boss-sized effects (roar rings, ram impact, floor-shake); anchor centre; layer `fx` (`ground_fx` for rings on the floor). The banner is a `card` 320 × 200 px on `ui` with no text in the art.
- **Animations:**

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Vacuum roar sound rings (overlay) | 6 | 12 | loop | Front-on |
  | Muffled-note icon on slowed weapons (overlay) | 4 | 8 | loop | Front-on |
  | Vacuum airflow lines (overlay) | 6 | 12 | loop | Aligned to travel |
  | Trap-pull streaks (overlay) | 6 | 12 | loop | Aligned to travel |
  | Trap vanishing puff | 6 | 12 | once | Front-on |
  | Smoke wisps and drifting fluff (overlay) | 6 | 8 | loop | Front-on |
  | Roomba ring light (overlay) | 4 | 8 | loop | Isometric (single facing) |
  | Roomba ram impact (rubble and dust) | 8 | 12 | once | Front-on |
  | Moth Queen cocoon | 6 | 8 | loop | Front-on |
  | Glitter dust trail (overlay) | 6 | 12 | loop | Aligned to travel |
  | Floor-shake rings (ground) | 6 | 12 | once | Isometric (single facing) |
  | Fur puffs | 6 | 12 | once | Front-on |
  | Challenge won fish burst | 8 | 12 | once | Front-on |
  | Challenge lost puff | 8 | 12 | once | Front-on |
  | Window entry draught cue (overlay) | 4 | 8 | loop | Front-on |
  | Floor banner in and out | 6 | 12 | once | Front-on |
- **Prompt:**

  ```text
  A sheet of separate cozy game effects, each centered in its own cell: concentric pale sky blue sound-wave rings, a small cream speech bubble holding a crossed-out music note, soft curved airflow streaks, a puff of grey dust with bits of cardboard rubble, a cream silk cocoon hanging from a thread, a burst of little golden fish shapes with sparkles, a grey puff with a small red cross, and a cardboard pennant banner with a blank cream panel. Soft clay toy look, warm light from the upper left, no text. View: UI
  ```

## App, screens and interface kit

### App icon (`app_icon`)

- **Name:** App icon / Pictograma aplicației
- **Role:** The icon on the iPhone home screen, in the macOS Dock and Launchpad, and in the App Store or TestFlight. It is the first thing anyone sees of the game.
- **Silhouette:** One chunky cat-tower platform with a kitten peeking over the rim and a yarn ball, reading clearly at 29 pt on the phone and 16 pt in a Mac menu.
- **Colors and materials:** `carpet_lavender` and `sisal` tower, a ginger and cream kitten, a `yarn_red` ball, on a warm `cream` to `rose` background. No text.
- **States to show:** iOS default (opaque square, full-bleed background, no rounded corners: iOS masks it), iOS dark (the subject on a transparent background, the system supplies the dark backdrop), iOS tinted (a greyscale version the system tints), macOS (a rounded-rectangle tile inside the 1024 canvas with the standard transparent margin, so it matches other Dock icons).
- **Facing:** Front-on, slightly from below, like the tower view.
- **Concept image:** `visual-references/02-tower-overview.png`.
- **Sprite:** UI; 1024 × 1024 px master (not a scaled canvas class: platform tools build every smaller size from it); anchor centre; no layer. The iOS default must have no alpha channel. The macOS tile is 824 × 824 px centred, with the macOS icon corner radius and a soft shadow inside the margin.
- **Animations:**

  Static. Variants: `app_icon_ios.png`, `app_icon_ios_dark.png`, `app_icon_ios_tinted.png`, `app_icon_macos.png`.
- **Prompt:**

  ```text
  An app icon for a cozy tower defense game: a chunky round cat-tree platform covered in lavender carpet on a thick sisal rope post, a ginger and cream chibi kitten peeking over the rim with big shiny eyes, a red yarn ball resting on the edge. Warm cream to soft rose gradient background, soft clay toy look, warm light from the upper left, centred bold silhouette that reads at very small sizes, no text. View: UI
  ```

### Splash and launch screen (`launch_screen`)

- **Name:** Splash screen / Ecran de pornire
- **Role** — The loading screen before the interactive sleeping kitten scene.
- **Artwork** — The original landscape splash is `art/brand/splash.png`. The portrait Web loader uses `art/brand/web/splash-portrait.webp` with a gold progress bar on the plum tower.
- **Framing** — The portrait crop keeps the full stitched title and kitten in the centre. Wider portrait windows reveal more of the room.
- **Prompt**

  ```text
  A ginger plush kitten gripping the rope rim of a lavender cat tower, red yarn ball, cream stitched Cat Tower lettering in two rows, warm window light. Extend the cosy room to both sides. Keep the face and lettering in the central half of the square and leave plum felt below the title for the progress bar.
  ```

### Game logo (`logo`)

- **Name** — Logo / Siglă
- **Role** — The Cat Tower wordmark on the sleeping perch screen.
- **Art** — `art/pilot/final/title_patch.png` (1536 × 1024, transparent), fitted to the available space. The remaining text uses Nunito.
- **Prompt** — A stitched fabric title patch reading “Cat Tower” in rounded, raised felt letters. Warm thread and a deep plum outline. Keep the words legible against a softly lit room. Transparent surround.

### Title and menu screens (`screens`)

- **Name** — Screens / Ecrane
- **Role** — Show the sleeping kitten, the invasion below it and the outcome of defending the bed. The client lays out the picture and controls side by side or in a vertical stack.
- **Opening** — `perch_asleep.png` with drifting sleep marks, the title patch and a rumble button. The tower shakes. `perch_awake.png` takes its place as the camera descends to wind-up mice on `tower_slice.png`. Both perch images are 1536 × 1024 with transparency.
- **Defeat** — Awake kitten, floor and wave reached, a defense tip and restart controls. The original generation offers a same-seed retry.
- **Victory** — Pull back from `tower_reclaimed.png` (1312 × 1199, transparent) to reveal sleeping cats down to the rug. Offer Human prestige or a new tower.
- **Prompt** — A small ginger kitten curled into a plush bed on a rope-wrapped cat tower. Match the shape, bedding and camera between asleep and startled poses. Keep the surrounding area transparent. For victory show all five levels reclaimed, kittens tucked into their beds and toys resting on the rug.
- **Reference** — `visual-references/02-tower-overview.png`. Runtime pictures live in `art/pilot/final/`. `TowerStory` supplies the camera, timing, sleep marks, mice and text.

### Interface kit (`ui_kit`)

- **Name:** Interface kit / Elemente de interfață
- **Role:** The shared parts every panel, card, button and toast is built from, so screens stay consistent and the engine can stretch them without new art. Several entries refer to them: the cream cushion toast, card frames, tooltips.
- **Silhouette:** Nine-slice pieces: a cream paper panel with a stitched edge, a cardboard card frame, a cushion-shaped toast, a felt button, a tooltip with a small tail, a tab, a toggle, a slider, a scrollbar, a checkbox, a close and a back button, a paw-shaped mouse pointer, a tap selection marker for the phone (a pulsing paw ring on the tile), a placement ghost outline, a weapon range ring, and a keyboard focus ring.
- **Colors and materials:** `cream` paper and cushions, `cardboard` frames, `sisal` stitching, buttons in `leaf` (confirm), `rose` (primary), `cream` (secondary) and greyed `cream` (disabled), `ink` text colour and edges, `alert` for invalid.
- **States to show:** Buttons: normal, hover, pressed, disabled, focused. Toggle and checkbox: off, on. Tap marker and range ring: valid (`leaf`), invalid (`alert`).
- **Facing:** Front-on; the tap marker, placement ghost and range ring lie on the board's isometric diamond.
- **Concept image:** none.
- **Sprite:** UI; nine-slice pieces at 1× with their stretch margins marked in the review log (panels 96 × 96 px with 24 px margins, buttons 160 × 48 px with 20 px margins, toast 240 × 64 px with 24 px margins), small controls on the `icon` canvas 64 × 64 px; exported `@2x` and `@3x`; anchor top-left (nine-slice) or centre (icons); layer `ui`. The tap marker, placement ghost and range ring are tactical `tile` 128 × 64 px on `ground_fx`, `@2x` only.
- **Animations:**

  Static. Variants: `ui_panel.png`, `ui_card_frame.png`, `ui_toast.png`, `ui_tooltip.png`, `ui_tab.png`, `ui_tab_active.png`, `ui_button_frame_normal.png`, `ui_button_frame_hover.png`, `ui_button_frame_pressed.png`, `ui_button_frame_disabled.png` (plain 9-slice button frames, even edges, no decoration), `ui_button_primary_normal.png`, `ui_button_primary_hover.png`, `ui_button_primary_pressed.png`, `ui_button_primary_disabled.png`, `ui_button_secondary_normal.png`, `ui_button_secondary_hover.png`, `ui_button_secondary_pressed.png`, `ui_button_secondary_disabled.png`, `ui_button_confirm_normal.png`, `ui_focus_ring.png`, `ui_toggle_off.png`, `ui_toggle_on.png`, `ui_checkbox_off.png`, `ui_checkbox_on.png`, `ui_slider_track.png`, `ui_slider_knob.png`, `ui_scrollbar.png`, `ui_close.png`, `ui_back.png`, `ui_pointer.png`, `ui_placement_ghost_valid.png`, `ui_placement_ghost_invalid.png`, `ui_range_ring.png`. Animated rows:

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | Tap selection marker, valid (pulsing paw ring) | 4 | 8 | loop | Isometric (single facing) |
  | Tap selection marker, invalid | 4 | 8 | loop | Isometric (single facing) |
  | Toast in and out (cushion plumps) | 6 | 12 | once | Front-on |
- **Prompt:**

  ```text
  A sheet of cozy game interface pieces, each separate and centred in its own cell, flat front-on with two-to-three tone shading: a cream paper panel with a stitched sisal edge, a cardboard card frame, a plump cream cushion-shaped toast, a rose pink felt button, a leaf green felt button, a greyed-out cream felt button, a cream tooltip with a small tail, a felt toggle switch, a round close button with a stitched X, a paw-shaped pointer. Dark plum contact edges, warm light from the upper left, no text. View: UI
  ```

### Command icons (`command_icons`)

- **Name:** Command icons / Pictogramele comenzilor
- **Role:** One icon per player action, used on buttons, the actions list, the help board and the recent events strip. Each protocol command a player can issue has one: place, upgrade, demolish, relocate, assign a kitten, buy, reroll the shop, reserve, claim a reservation, expand storage, use a consumable, start the wave, choose a floor, accept a challenge, pack up, unplug (the Cord Cutter's trick against the Vacuum), Human prestige, inspect, help, save, load, new run and quit. Pause, resume and speed are in Time controls.
- **Silhouette:** A chunky household object per action: a hammer and nail (place), an up-arrow ribbon on a wrench (upgrade), a crumpling box (demolish), a box on little wheels (relocate), a kitten paw on a cushion (assign), a fish coin (buy), a circular yarn arrow (reroll), a ribbon bookmark (reserve), a hand-written tag (claim), a taped-on box section (expand storage), an open paw (use), a cat bell ringing (start wave), a staircase (choose floor), a crossed sword-shaped feather (challenge), a backpack (pack up), a plug coming out of a socket (unplug), a pair of hands (prestige), a magnifying glass (inspect), a question-mark cushion (help), a floppy disk made of cardboard (save), an open box (load), a fresh seedling (new run), a door (quit).
- **Colors and materials:** Household materials in the palette; constructive actions lean `leaf` and `mustard`, destructive ones `alert`, neutral ones `cream` and `sisal`.
- **States to show:** Normal, disabled (desaturated, drawn by the engine).
- **Facing:** Front-on.
- **Concept image:** none.
- **Sprite:** UI; `icon` canvas 64 × 64 px (master 256 × 256); anchor centre; layer `ui`; exported `@2x` and `@3x`. Reuse an icon another entry already defines (the fish, scrap, storage, reservation) instead of drawing a second one.
- **Animations:**

  Static. Variants: `cmd_place.png`, `cmd_upgrade.png`, `cmd_demolish.png`, `cmd_relocate.png`, `cmd_assign.png`, `cmd_buy.png`, `cmd_reroll.png`, `cmd_reserve.png`, `cmd_claim.png`, `cmd_expand_storage.png`, `cmd_use.png`, `cmd_start_wave.png`, `cmd_choose_floor.png`, `cmd_challenge.png`, `cmd_pack_up.png`, `cmd_unplug.png`, `cmd_human_prestige.png`, `cmd_inspect.png`, `cmd_help.png`, `cmd_save.png`, `cmd_load.png`, `cmd_new_run.png`, `cmd_quit.png`, `cmd_pause.png`, `cmd_resume.png`.
- **Prompt:**

  ```text
  A set of chunky front-facing game icons, each separate and centred in its own cell: a small toy hammer with a nail, a wrench with a mustard up-arrow ribbon, a crumpling cardboard box, a cardboard box on little wheels, a kitten paw pressing a cushion, a golden fish coin, a circular red yarn arrow, a ribbon bookmark, a brass cat bell ringing, a magnifying glass, a plug pulled from a wall socket. Simplified two-to-three tone shading, strong silhouettes, dark plum contact edges, warm light from the upper left, no text. View: UI
  ```

### Generation badge (`generation_badge`)

- **Name:** Generation badge / Insigna generației
- **Role:** After a Human prestige the run carries a generation number, and each generation is 10 percent harder, capped at 50 percent (generation 6). The badge shows the generation on the HUD, the save slot and the prestige summary; a small featured-enemy tag marks the enemy kind the remix draws twice as often, on the wave preview and in the prestige summary.
- **Silhouette:** A round rosette with stitched ribbon tails and a number of small paw pips (one to five, then a crown for the capped generation 6 and later). The featured-enemy tag is a small spotlight cone that frames the enemy's own icon.
- **Colors and materials:** `mustard` rosette with `rose` ribbons; pips in `cream`; the crown in `mustard` with a `yarn_red` jewel. Spotlight in pale `cream` with an `ink` edge.
- **States to show:** Generation 1 (no badge), generations 2 to 6 (one more pip each), generation 6 and later (crown), featured-enemy tag.
- **Facing:** Front-on.
- **Concept image:** none.
- **Sprite:** UI; `icon` canvas 64 × 64 px (master 256 × 256); anchor centre; layer `ui`; exported `@2x` and `@3x`. The generation number itself is engine text on the rosette.
- **Animations:**

  Static. Variants: `generation_badge_2.png`, `generation_badge_3.png`, `generation_badge_4.png`, `generation_badge_5.png`, `generation_badge_6.png`, `featured_enemy_tag.png`. Animated rows:

  | State | Frames | FPS | Play | Directions |
  |---|---|---|---|---|
  | New generation (rosette pops on, ribbons flutter) | 8 | 12 | once | Front-on |
- **Prompt:**

  ```text
  A round mustard yellow felt rosette with two rose pink stitched ribbon tails and a ring of small cream paw-print pips, a blank centre for a number, chunky and soft, simplified two-to-three tone shading, dark plum contact edge, warm light from the upper left, no text. View: UI
  ```
