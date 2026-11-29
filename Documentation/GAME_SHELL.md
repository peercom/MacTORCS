# The game shell

The application used to open as a desktop document window: a toolbar of
buttons, a file dialog to pick a session folder, a sheet to configure a run.
It opens as a game: one window, a start screen, and the screens a racing game
has — mode, circuit, car, options, loading, the race with a HUD, a pause menu,
results, a championship, settings, controls and credits — over a library of
circuits and cars that combine freely.

## Content: circuits and cars, any with any

Prepared content used to be a *session*: one folder welding one car to one
track. The game now reads three kinds of folder:

- a **track package** (`track.json`): the track document, the shared surfaces
  and objects, the compiled scenery and its images;
- a **car package** (`car.json`): the car and category documents, the compiled
  body and wheels, its shadow and light images;
- a **session** (`driving.json`), as before, which reads as both at once.

`DrivingContent.load(track:car:opponents:)` loads any track with any car and
the further car models a field will use; `DrivingContent.load(_:)` on a
session folder is the same call with one folder for both. `CarContent` and
`TrackContent` are the two halves.

`ContentLibrary` scans the folders the player has added, plus the game's own
`Application Support/TORCSMac/Content`, to a bounded depth (never into a
package, a hidden folder or past three levels) and describes each package
without loading its models:

- `TrackDescriptor` — name, category, author and description from the header,
  the built road's length, width and number of corners, a `TrackMap` (the
  centreline fitted to the unit square, with the transform that puts a world
  position on it), and the package's preview image if it has one;
- `CarDescriptor` — a display name (the original's class cars are named after
  their files, so `car3-trb1` reads "TRB1 No. 3"), its class, mass, gears, rev
  limit, peak power from the torque curve, drivetrain, and its preview.

Duplicates collapse to the package with a preview. A package that cannot be
described is listed under Settings › Content rather than emptying the menus.

### Building a library

```sh
python3 Scripts/prepare-content-library.py /path/to/torcs-1.3.9
```

prepares a selection of circuits and cars (or `--all`, or `--tracks a,b`,
`--cars x,y`) into the game's content folder as single packages, copies the
generated material sets once to `<library>/materials` and the original's sound
samples to `<library>/sounds`, and has the game render a menu preview of each
car standing on a real grid and of each circuit from the back of its grid
(`TORCSMac --render-preview car|track <track> <car> <out.png>`). It can be
run again to add to a library. `prepare-driving-session.py` gained the single
package modes it uses (`--track NAME` or `--car NAME` alone, `--preview`).

Run on the local install here it prepared **18 circuits and 22 cars**, about
1.3 GB. Getting every one of them to import took five corrections, each to
what the original accepts:

| Content | What it does | The original | Now |
|---|---|---|---|
| car3-trb1 | `max="350.0.0"` | reads numbers with `sscanf("%g")` | longest leading number |
| corkscrew | a stray `-->` as text in a section | has no character-data handler | text between elements ignored |
| e-track-4 | references `&default-objects;` undeclared | its parser skips it | skipped, with nothing from it |
| brondehach, e-track-6, g-track-1, wheel-2 | vertices no surface references | leaves their UV storage uninitialised, never draws them | zero, never drawn |
| g-track-3, street-1 | `texture "(null)"` | fails to load it, draws untextured | no texture for that layer |

The preparation script also read a commented-out `Light` section as content
(car1-ow1); it now strips comments first. The packages copy textures and
sounds whose per-file attribution is unresolved, so they stay local, as the
sessions did.

## The ground's textures

Grass is 60 to 85% of every circuit's surface, and it was drawn as a flat
olive plane. Three things were wrong, and the texture itself was only one.

**Scale.** A generated set is made to tile every two or three metres. The
original scenery spreads one repeat of a texture over twelve to twenty
metres of ground, because its textures were 256 texels wide, and a
generated set substituted for one was drawn at that size: its grain five
times life size, which reads as a blur. A substituted set is now repeated a
whole number of times within each of the original's repeats, the nearest to
its own tile size (`RenderMesh.metresPerTextureRepeat`, and whole so that
the texture still wraps where the mesh's coordinates do).

**The recipes.** In `RecipesTerrain.swift`:

- *Grass* took its blades from stretched noise, which gives a grain and no
  blade. It is now laid down as blades: strokes five centimetres long, dark
  at the root and light at the tip, three deep, each its own green, more of
  them straw where the ground is drier, with clumps a hand across standing
  higher and lighter. It is made for a tile of eight metres at 2048 texels,
  the same four millimetres a texel it had.
- *Rock*, new: bedded, jointed and broken, with iron below the joints and
  lichen on the faces. It replaces the cuttings whose artwork was 256
  texels over thirty metres of cliff (Alpine 1, G-Track 2). The larger
  rock faces are photographs composed top to bottom, grass at the lip and
  scree at the foot, and keep their own.
- *Snow*, new, for Alpine 2: nearly white and nearly matte, so its surface
  carries it, drifts and ripples and a grain of crystals.
- *Asphalt*: each stone its own grey, a few pale and a few nearly black,
  and slight mottles a pace across.

A tile must not have landmarks. The first grass had dry patches two metres
across, three or four to the tile, and every hillside showed them as a grid:
the eye finds a repeat by what stands out in it. Nothing in these sets is
much over a metre, a hundred or more of each thing to the tile, and a test
holds the grass to that.

**What a tile cannot hold** is what changes over tens of metres, a lighter
rise or a darker hollow. That is laid over the ground by the renderer from
the place itself: two scales of noise in world space, taken at the vertices,
lighter and a little yellower one way and darker the other
(`DrawUniforms.fade.w`, `MaterialLibrary.macroVariation`). Grass drifts
most, rock and bare earth less, asphalt and concrete a little, and what a
factory made not at all.

**Names.** Forza's verges (`GRAS2B.png`, a fifth of its surface) were not
matched by the grass rule and kept their original; they, the low-resolution
rock, snow, concrete slabs and cement are now in `MaterialLibrary.rules`.

One fault showed only once the rock had joints. A face turned away from the
sun was lit along every crack: a crack's wall leans toward the sun where the
face leans away, and an open face is in no shadow the map knows of. Direct
light now fades out as the face itself, not its normal map, turns from the
sun.

The cost, previous commit on the previous library against this one, medians
of five at 2880 x 1720: 5.05 to 5.11 ms on CG Speedway 1, 5.78 to 5.91 on
Alpine 1, 6.67 to 6.81 on Forza, where the verges now carry a normal map
they did not have. The two grass sets are 8 MB each on the GPU, four times
what they were.

### The road's wear, and two surfaces remade

The road is two fifths of every frame and was one even surface from kerb to
kerb. Its asphalt is a tile two metres across and can hold nothing larger
than a hand; but a road's history is all landmarks. So it has a second map
(`RoadWear`, `road-wear.png`), laid along the road and across it rather
than tiled: 96 m of road by its whole width, edge to edge. In it:

- the three strips the mat was laid in and the days' work it was laid by,
  each piece its own tone, with the joints between them, sealed with tar
  in the stretches where they have opened;
- cracks running with the road, most of them sealed, and a few short ones
  across it;
- repairs, a rectangle cut out and filled, darker while newer than what is
  round it and paler once older;
- spills, drawn out along the road;
- dust and clippings along both edges, where no tyre clears them.

Four quantities, a channel each: tone, roughness, tar and grime. The road's
shader takes it with one more sample, in the pipeline only a road with
markings uses, and applies it under the paint. The same joints come round
every 96 m, so how heavily they show follows the ground's drift along the
lap: a stretch where they are faint keeps the eye from counting them.

*Concrete* was an even grey, which is new concrete and why every wall
looked like card. It is now concrete that has stood outside: pits where air
was trapped against the form, crazing, sand showing where the skin has worn
through, lime in pale blooms and damp in small mottles. The first version's
damp was a dozen dark blots to the tile and the wall had spots.

*Sand* was a beach, rippled every fifteen centimetres, which across a
run-off read as corduroy. It is now a trap's bed: coarse sand with stones
in it and hollows that hold the damp.

The cost of the three, previous commit against this one on the same
library: 5.32 to 5.39 ms on CG Speedway 1, 5.97 to 6.09 on Alpine 1, 6.79
to 6.89 on Forza. The wear map is 1.4 MB on the GPU.

To regenerate and install:

```sh
swift run -c release torcs-matgen --all --out Artifacts/materials
python3 Scripts/prepare-content-library.py /path/to/torcs-1.3.9
```

The second now copies the sets again whenever they have changed; it used to
copy them once.

### What stands along the track

The ground's sets are the same all over; a tyre wall, a kerb and a guard
rail are objects, and their sets (`RecipesFurniture.swift`) are laid out as
the object is.

*The tyre wall* was drawn as rings, a tyre seen from its side, two to a
stack: on the wall's face that was a wall of tyres standing on their treads
with their holes toward the track. Tyres in a wall lie flat in bolted
columns and show their tread. The set is now that: six tyres up a tile
1.3 m high, two stacks along it, each tyre a drum with shoulders, three
grooves and its own sipes, some worn nearly smooth, none quite plumb on the
one below, the top row painted white and scuffed. The wall's top is the
same tyres from above and so is another picture: its geometry is a batch
of its own (`FurnitureGeneration.tyreWallTops`) on a set of its own
(`tyre-top`), one painted ring to a stack. The back face's normal pointed
up, left from when the top shared its vertices, and now points back.

*The kerb* was paint on flat stone. It is now what a kerb is to the eye:
precast blocks a metre long, red and white by turns, with sixteen sawtooth
ribs to the two metres; paint worn from the crests, dirt in the troughs,
rubber laid along it and flakes gone.

*The guard rail* was one W-beam the height of whatever it was drawn on, so
a metre of barrier was one beam a metre tall. At a circuit rails go up
three deep, and the tile is that: three beams, each two ribs and a valley,
lapped and bolted at its middle, zinc spangle, white bloom, rust at the
bolts and the cut edges, and rubber, paint and bright metal along the ribs
where cars have been. Wheel 1's `barrier-metal` walls, which were flat
grey, now take it too. It is steel and is not drawn as metal: as a metal
the ribs mirrored the sky on their upper faces and the ground on their
lower, and in shade the rail was blue and tan stripes at any roughness.
Weathered zinc is a dull grey skin, and drawn as one it is right in sun
and shade.

These three are not repeated to their own scale as the ground's sets are
(`MaterialLibrary.tilesFreely`): three beams across a rail repeated twice
is six. They are drawn once across the artwork's own repeat.

Cost, previous commit against this one, each on its own library, taken
alternately on a machine warm from a test run (so compare across, not with
the figures above): 7.35 to 7.31 ms on Wheel 1, 6.50 to 6.52 on CG Speedway
1, 7.29 to 7.36 on E-Track 6, 6.96 to 7.00 on E-Track 3. Nothing: the same
samples from maps of the same size, and one more draw for the tops.

### Walls, fences and buildings

What is built beside a circuit was three sets, concrete for anything named
`wall` or `barrier`, a brick and a chain link, and none of them was right.

**A barrier is what its texture is a picture of.** The road's barriers are
generated from the track's segments and were named for their surface:
`barrier`, `wall-1-e2`, `barrierg3`, whatever the circuit's author called
it, and every one of them came out a concrete slab. But the surface also
names a texture, and that says what the barrier is. TORCS's own
`tr-barrier.rgb` is a photograph of a guard rail, and so are the ones
E-Track 2 and 3 and Wheel 1 use in its place; Alpine 1's `mur2` is a stone
wall; Corkscrew's is a fence above a rail. So a barrier whose texture maps
to a set is grouped under the texture's name (`TrackSurfaceAssembly.
roadBatches`, `RoadGeneration.Parameters.barrierGroups`), and the rules
send the rail photographs to `armco`. Street 1, the Alpines, E-Track 2, 3
and 4 and Corkscrew have guard rails where they had grey slabs.

A rail or a fence is drawn once up its barrier whatever the barrier's
height (`MaterialLibrary.fittedTile`, `Parameters.fittedBarriers`): by the
metre, a barrier a metre high showed a beam and a half of a two-metre tile.

**The sets** (`RecipesStructures.swift`), each with the top of the picture
at the top of the wall, because what marks a wall runs down it:

- *concrete-wall*: cast in place. Panels 2.4 m wide with a joint between,
  lifts 1.2 m high with a fin of grout between, four form-tie holes to a
  sheet each weeping rust, bug holes, the rain's runs dark and the lime
  pale. The slab set stays for what lies down: paddocks, pit aprons.
- *stone-wall*: field stone in mortar, each stone its own colour, tilt and
  grain, lichen on the damp ones.
- *brick*: the old one had four bricks to the metre, a quarter of a metre
  long. A brick is 215 by 65 mm: eight to a tile of 1.8 m, twenty-four
  courses, stretcher bond, red and orange and burnt, joints struck back.
  The pit garages on every circuit were built of it, until they were
  given blockwork (*Pit buildings and garages* below).
- *chain-link*: one panel, three metres from post to post: a 60 mm diamond
  of woven wire, a rail along the top, a tension wire along the foot. The
  old one was eight diamonds to the metre, drawn as a mirror, and on
  Corkscrew's barriers, which are not alpha-tested, it was a wall-high band
  of reflected sky and ground.
- *catch-fence*: that panel above the guard rail's three beams, for the
  barriers that are both.

**Cutouts.** A set with holes in it (`MaterialLibrary.isCutout`) makes
its generated barrier alpha-tested and two-sided, keeps its coverage down
the mip chain, and is the only kind of set an alpha-tested batch of the
original scenery takes: a fence for a fence. Nothing with holes takes a
solid set.

**What keeps its own** (`MaterialLibrary.keeps`). `walls.rgb` and
`walls2.rgb` are the fronts of a village's houses, doors and shutters and
all, and matched the rule for `wall`: on Alpine 1, G-Track 3 and Street 1
the houses were concrete boxes. They are houses again.

**Buildings** are boxes with a photograph of a building on them, composed
top to bottom, and no tile can replace that. But the photograph says where
the windows are. So a building keeps its picture and is given, from the
picture, the maps it never had (`FacadeStructure`, bound in
`SceneResources` to textures `MaterialLibrary.isFacade` names): glass where
a patch is darker than the wall round it and grey, smooth and set back a
little, and wall everywhere else. Windows show the sky. Three things were
tried and taken out: sky-blue as glass (a blue shed and every slate roof
became mirrors), the picture's light and shade as relief (an office front
of blinds became crumpled foil), and the answer texel by texel (the shadow
under each sill became a row of glints). What is left is modest and uneven:
on a pale front with its blinds down it finds the few windows whose blinds
are up.

Not done: a barrier whose texture is a row of trees or a line of parked
cars is still a concrete wall. (One whose texture is an advertisement now
keeps it: see *Advertising* below.) Wire and bar fences in the original
scenery keep their artwork.

Cost, previous commit against this one, taken alternately: nothing on
Street 1, Alpine 1, Wheel 1 and E-Track 2 (7.5 ms both); 6.96 to 7.12 ms on
Corkscrew, whose barriers are now fences seen through from both sides. A
first run after installing new sets read 2.5 ms slow on E-Track 2 and did
not repeat: the sets were being encoded.

`--frame-cost` has two new switches: `--turn DEGREES` looks that far to
the left of the road at each viewpoint, at what stands beside the track,
and `--substitutions` lists which textures a set replaced.

### Trees, grandstands and crowds

**Trees.** Away from Aalborg a tree is a photograph on a card, or two
crossed, and a card has one normal: all of the tree bright when the sun is
before it, all of it black when the sun is behind, and from the card's back
it was lit with its front's normal, so half of every crossed pair was black
paper. Now a tree's card keeps its photograph and gets, from it, a form
(`FoliageStructure`): the cut-out blown up like a balloon, so that every
texel faces the way a crown of that outline would there, with a little of
the photograph's own light and dark for its clumps. It is bound to cut-out
batches whose texture's name begins as a tree's (`MaterialLibrary.
isFoliage`), at half the picture's size, and those batches are lit as the
Aalborg trees are: from both sides, with the normal mirrored in the card
for the back face, and a little light through the leaf. Their roughness is
set matt; several were written shiny, and a crown with a form glinted.

Two versions were taken out. With more of the fine scale in the form, every
gap in the leaves tipped the light its own way and a tree seen close was
smears, like wet paint. And `_tree` anywhere in the name is not a tree:
these circuits end the name of every cut-out that way, flags (`GBtree`),
trusses, rows of spectators (`GSPAtree`, `ppla_tree`).

The result is plainest on walls of forest (Forza, Brondehach), which were
milky and are green, and on single trees against the light (Street 1),
which were black and have a lit side. A card seen close is still a card.

**Grandstands.** Two sets (`RecipesStands.swift`): *stand-seats*, the
steps of a stand from above, a concrete tread with a painted nosing and a
row of blue tip-up seats, for the sixteen-texel plaid (`tribb01`) five
circuits lay on their stands' treads; and *corrugated*, ribbed painted
steel sheet with laps and fixings, for the cladding (`tribb02`). On the
stands looked at, both are almost wholly hidden by the people sitting on
them.

**Crowds** keep their photographs. Most of a circuit's crowd is rows of
seated people cut out on cards, and those are good. Three textures are a
small photograph of a crowd laid over a whole deck, twelve centimetres to
the texel, and a set was drawn for them: ten rows of fourteen figures in
the shirts and caps of a race crowd. On the deck it replaced, at the
distance and the angle a stand is seen from, it was darker and streakier
than the blur it replaced, and it is not in the tree.

**Barriers again.** The guard rail drawn once up its barrier, from the
last commit, was three beams a metre and a half deep each on Brondehach,
whose barriers are four and five metres high. A rail's tile is now a metre
of rail and a taller barrier takes a whole number of them
(`MaterialLibrary.fittedHeight`); and a barrier over 1.8 m with a rail for
its texture is what such a barrier is at a circuit, a rail with a catch
fence on it (`TrackSurfaceAssembly.tallestRail`).

Cost, previous commit against this one, each track run once first: 8.35 to
8.47 ms on Forza, 7.33 to 7.44 on Brondehach, 7.48 to 7.54 on Alpine 1,
nothing on Street 1 and E-Track 2. The forms are uncompressed, a quarter
of each tree picture's texels.

### The sky, its clouds, and the land round the horizon

The sky is the atmosphere's own and stays so. What it lacked was anything
in it. A dry day was a bare blue dome; an overcast one was four octaves of
value noise worked out at every pixel and cut off at a threshold, a tan
ceiling with holes; and where the circuit's terrain ended, a few hundred
metres past the track, there was the sky's own ground, a pale band along
the foot of it. TORCS drew a photograph round each circuit; nothing here
drew anything.

Two kinds of map are now generated with the sets (`SkyMaps.swift`, written
by `torcs-matgen --all` beside them) and the sky pass is drawn from them
(`skyFragment` with `skyMapped`, a second pipeline; `ForwardRenderer.
cloudMap`, `horizonMap`, set by `dressSky(from:directory:track:)`):

- *cloud-map*, a tile with a shape to a channel: where cumulus is, billows
  inside billows; the fine lumps that eat at a heap's edge; cirrus, the
  same noise drawn out along the wind; and how thick the heap is
  thereabouts. The sky samples the heaps at 1500 m and the cirrus at 9000,
  thresholds the first by the coverage as the noise was, and shades it:
  the side of a heap toward the sun is white, the far side in its own
  shade, the middle of a thick one grey underneath. A cloud's light is
  taken most of the way to grey: with the sun's own yellow the clouds were
  beige.
- *horizon-hills*, *-mountains*, *-snow*, *-dry*: the land beyond the
  circuit, all the way round, 14° of it: a plain running out to the
  horizon and ridges standing behind one another above it. Its colour is
  the land's, lit when it is drawn; its alpha is how much of the sky behind
  the air between lets it hide, which is how haze is kept without knowing
  what colour the sky will be. Which one a circuit gets is told by its
  name (`HorizonMap.kind(forTrack:)`): the Alpines and Aalborg are in
  mountains, Corkscrew and E-Track 6 in dry country, the rest among hills.

A fair day now has a third of its sky in cumulus and some cirrus above
(`ForwardRenderer.fairSky`). They are in the sky and nowhere else: the
ground is lit as under a clear sky, so the heaps keep twenty degrees clear
of the sun, where a cloud over ground in full sun would be a lie. The
weather's overcast is the same map at full cover and still hides the sun.

Without the maps (a library made before them, or a test) the sky is what
it was, noise and all, from the first pipeline.

Cost, previous commit against this one: 7.58 to 7.71 ms on E-Track 2, 7.13
to 7.28 on Corkscrew, 7.03 to 7.13 on Street 1: five samples at each pixel
of sky. The maps are uncompressed, 13 MB together.

Not done: the clouds cast no shadow on the ground and are not in the
reflections, which still see the clear sky; and the horizon is hidden by
the circuit's own banks from most of most laps.

`--frame-cost` has an `--overcast` switch for the sky under full cloud.

### The cars: tyres, rims and lamps

A car keeps its own painted atlas; that is the car. What the atlas could
not give it is its tyres. A modelled wheel (`wheel3d.png`) is textured
from a picture of a wheel seen from its side, rim and sidewall, and the
tread, from the side, is the picture's last ring of texels: one colour.
Nothing drawn in that picture can put a groove on a tyre, and from behind
a car a tyre is all tread.

- **Parts.** A wheel's nodes had no names the classifier knew, so the tyre
  was paint under a clear coat with everything else, and the spoked face,
  `WIRIM`, was glass by the rule for windows. They are now `tyre`, matt
  rubber, and `rim`, alloy under lacquer (`CarMaterials`). All metal and
  no coat, a rim took the colour of the ground it mirrored and every
  silver wheel was bronze.
- **Its own coordinates.** `TyreUnwrap` makes a tyre's coordinates again
  from its shape: `u` round the axle, twice round to the texture, `v`
  across the section from bead over tread to bead, the tread always the
  same band of `v` whatever the tyre's proportions. The axle is found as
  the one way the tyre is not round: the wheel models are a unit across
  every way, scaled to the car's wheel when drawn, so their width says
  nothing, and going by the shortest side put the sidewall's letters on
  the open-wheeler's tread. Vertices stay shared but along the line where
  the angle wraps.
- **The set** (`car-tyre`, `RecipesCars.swift`), drawn to those
  coordinates: four grooves round the tread, sipes across its ribs, blocks
  on its shoulders, polished down the middle with dust in the grooves; on
  each sidewall a rim protector, ribs under the shoulder, and TORCS RACING
  in raised white letters, twice round.
- **Turning.** The wheel has four models by speed, their rims more blurred
  each. The tyre of the three that turn takes `car-tyre-rolling`, the same
  tyre averaged round: the grooves stay, the sipes and the letters become
  bands. A sharp tread on a wheel at speed strobes.
- **Lamps.** Head, tail and other lamp lenses take a moulded pattern over
  the atlas's colour (`lens`, a detail set like the paint's flake): rows
  of flutes crossed by pillows.

Without the sets (`MaterialLibrary.has`) a tyre keeps its atlas and the old
tread detail.

Not measured cleanly: the Mac was running another workload when this was
timed, and the previous commit's own frame read 13 ms offscreen against
its usual 7.5. Interleaved under that load the two builds were level,
13.19 and 12.92 ms on E-Track 2; the wheels are a few thousand pixels and
a few thousand vertices a car. In the window a six-car race held 60 fps,
after a first run at 41 while the new sets were being encoded.

### Cabins and drivers

A car's cabin and its driver are painted on its atlas with everything
else, and had one surface between them: a cloth weave tiled over
dashboard, steering wheel, roll cage, dials, helmet and overalls alike,
all of it matt. From the seat of the 155 DTM the red A-pillar was woven
red cloth.

The picture says what each thing is, by its colour, well enough to tell
four materials apart, and a map is made from it for the car's `interior`
and `driver` parts when the car is loaded (`CabinStructure`, bound in
`SceneResources`, one map to a picture):

- *paint*, anything strongly coloured, a helmet, a cage, a pillar: smooth
  and glossy;
- *trim*, anything dark, dashboard, wheel rim, harness: a fine twill, half
  matt;
- *skin*, the tan of a face or a hand: smooth, a little shine;
- *cloth*, what is left, pale grey to white, overalls and seats: a plain
  weave quilted in diamonds, quite matt.

The map is finer than the picture, four texels to one for a 256-texel
atlas, because a weave is finer than anything painted at that size. Two
things were changed on the way. Trim was first a moulded grain, and where
the atlas is stretched over a dashboard it was blobs; and the line between
trim and cloth was first drawn near black, so a grey dashboard was half
one and half the other, texel by texel.

It shows from the seat, in the few cars that have a cabin modelled (the
155 DTM, the Impreza), and there mostly as what is no longer cloth. From
outside, through the glass or over an open cockpit, the difference is
slight: the open-wheeler's helmet looks as it did. Loading a field of four
models took 2.8 s where it took 2.6.

`--frame-cost` takes `--view NAME` for any of the game's cameras (`driver`
is the seat) and writes that view with `--dump`.

### Liveries: every driver's own paint

A car model has one painted picture, so a field of one model was that many
copies of one car: six blue cars with `www.torcs.org` down their sides. Now
every entrant but the player races in a livery of their own: a body colour,
a second colour laid in one of six patterns (stripes over the car, a sill,
a sweep, a nose, a hoop, a belt), fine lines of a third, and a race number
in a white disc on each door and on the bonnet (`CarLivery`). A driver is
the same colours and the same number in every race and on every model:
fourteen sets of colours, then the same again in other patterns, eighty
designs before one repeats. The player's car is as its model was painted
unless they choose otherwise (*The player's own*, below).

A livery is a second picture made from the model's own, and it is made on
the car, not on the picture:

- **Where each texel is.** The body's triangles are drawn into the
  picture's own space, and every texel bodywork is drawn with is given its
  place on the car and the way it faces (`CarLivery.canvas`). A stripe is
  then a band of the car's width, a number a disc at the middle of a door,
  whatever the picture's layout: no car needs anything said about it. What
  another part is drawn with, a lamp's lens or the glass, is left alone.
- **What is paint.** The commonest colours of those texels, any that
  covers a twenty-fifth of them (`paints`). A coloured paint is known by
  its hue in light and in shade, so a picture with its shading painted in
  (the classics) keeps it under the new colour; a white or grey one only
  near its own tone, or every grille would be bodywork. Black is counted
  last: five models draw their floors and arches with black stretched over
  half the picture, and were first read as black cars and left unpainted.
  A second paint is a colour or a white, never a grey: the 406's windows
  are painted on its picture in grey, a twentieth of it, and were
  repainted with its doors. And nothing in deep shade is paint: what is
  that dark is a window's seal as often as a door.
- **What was stuck on it.** Lettering, numbers, flames and marbling are
  white or coloured and are not paint: they are painted over, with the
  dark line round a white figure and the black figure in a white disc
  (`stickers`). The car's own dark and grey things stay, the lines between
  its panels and its vents, and so does anything on its nose or tail,
  where lamps are painted. Where two paints met, the texels between are
  neither, and each edge of the old design was a line on the new: a texel
  with plenty of two paints about it is paint. White and grey are judged
  together, and a colour must be a colour: the light edge of a painted
  window is not a white sticker, nor a dark grey texel with a little blue
  in it a blue one. Either took the black line round the window off with
  it, in dashes.
- **The picture.** Read once per model at its own size, painted per
  driver at 1024 texels at least (`enlargement`): a number on a car whose
  picture is 256 across was a smudge. Past each island's edge, where the
  picture was the old paint, it is given the edge's new colour, because
  the smaller copies a distant car is drawn with mix in what lies there.
  What is drawn there and is not paint stays: a line round a window lies
  just outside the island that shows it.
- **Three that keep their stickers.** The rally cars' pictures are
  photographs 256 across, more sticker than paint; with the stickers off
  they were patches. One paint is changed for the driver's colour, the
  commonest that is a colour, and the rest is left (`Reading.busy`): the
  Lancer's red chevrons become the driver's, on its white.

Each livery is one more body in the renderer with the geometry shared and
the picture its own (`SessionRenderResources.liveries`), block-compressed
and kept in the texture cache under the model's picture and the design, so
it is made once.

Two parts were misread by their names and are put right, since the baker
goes by them: `BODYCOCKPIT`, the whole middle of TRB1 No. 3, was cabin
trim, matt and unpainted; and every `WIPER` was a window.

Cost: nothing in the frame. Eight cars on the grid of CG Speedway drew in
10.2 ms with liveries and without (`--plain`), and in the same 535 draws:
bodies were never drawn together. Loading takes a second more the first
time a field of eight meets (seven pictures made and compressed) and 0.3 s
after that. A livery is 0.7 MB on the card, 2.7 MB for the 155 DTM. In
the window a race of six cars of four models, five of them in liveries
(`--autoplay` now says how many), held 60 fps and started in 3.6 s the
first time and 2.7 s after.

**The player's own.** The car screen has a row for it (`LiveryPicker`):
the car as painted, or one of the fourteen sets of colours, a pattern and
a number from 1 to 99, kept between launches (`PlayerLivery`). The driver
whose colours the player takes races in a fifteenth set kept for that, and
one whose number it is in 99, so nobody else's car changes
(`CarLivery.design(entrant:beside:)`). The car's picture on the screen is
drawn again in the livery: a second copy of the game renders it in the
background, as the library's pictures were made (1.8 s), the last picture
stays up meanwhile, and the newest two dozen are kept in the caches
(`LiveryPreview`). `--render-preview` takes `--livery-colours`,
`--livery-pattern` and `--livery-number` for it. In the window a race of
six cars, the player's in a livery with the rest, held 60 fps and started
in 2.6 s once the pictures were kept.

Not done: a black number painted
straight on the paint stays (TRB1 No. 7's 31), being no different from a
vent; so does lettering on a nose or tail. The classics and the rally cars
draw both sides from one picture, where a number would read backwards on
one of them, and have none on their doors. The liveries are not in the
menus or the standings, and the pit crews' colours are not their drivers'.
Every paint has the same gloss.

`--frame-cost` has more switches: `--orbit DEGREES[,…]` looks at the car
from round it (`--orbit-distance`, `--orbit-height`, `--orbit-back`),
`--field N` stands N cars on the grid in their liveries, `--livery N`
puts the one car in entrant N's, `--plain` leaves them all as painted, and
`--livery-report` says what the baker made of the car and how coarse its
mesh is (with `--livery-dump FILE.png`, the picture itself).
`TORCS_LIVERY_FRESH` in the environment paints again whatever is kept.

### Coarse cars keep their shape

Every car's body was Loop-subdivided twice (`MeshSubdivision`). That
draws each vertex toward its neighbours, which on a touring car of five
thousand triangles is a millimetre and on a car of fifteen hundred is the
car. The Daytona's roof sank until its cabin's lining stood through its
windows as white frames, and its bumpers melted; the rally cars' doors
dented where creased edges met smooth ones; the NSX, six hundred
triangles, lost its nose. Six of the twenty-two are that coarse, by the
mean length of their edges: over 0.2 m (the NSX 0.39, the rally cars
0.28, the Daytona and the Dino 0.20 to 0.24) where the rest are 0.19 and
under.

Those six are now left as their artists made them and only shaded
smooth, each normal the average of the faces about its vertex within
fifty degrees of its own (`MeshSubdivision.refine`, `smooth`). They are
angular, as they always were, and whole. Wheels are not judged: a wheel
is modelled a unit across and its edges say nothing.

The library's car pictures had been made with the fault in them and were
made again, all twenty-two.

### Advertising: boards, banners and painted walls

The advertisements are the circuits' own artwork and stay so. Three things
were wrong with how they were drawn, and none of them was the artwork.

**The pit walls were not there.** A circuit's pit wall is a *border* whose
style is `wall`, a metre high, and five circuits paint a sponsor's name
along it: MEGAFUEL on E-Track 3, FlatSpot on Wheel 1, IMPROVEYOU on
E-Track 2, www.torcs.org on Michigan. The cars are stopped by such a
border (`TrackWallCollision`), but the road generator drew every border
as a flat strip, so the wall stopped them unseen. `RoadGeneration` now
stands a wall-style border up, as the three strips of a barrier: the face
to the road, the top across the border's width, the back. Corkscrew and
Brondehach gain walls the same way, with no advertisement on them.

**A wall's paint was dropped.** A generated wall was drawn with a set
chosen by its texture's name, and `megafuel-wall.png` was a wall, so
concrete. The walls that are pictures of paint are now named
(`MaterialLibrary.paintedWalls`: the four above, Michigan's red and white
striped wall, G-Track 1's green and yellow one, E-Track 2's
hazard-striped plank) and keep their picture,
where the circuit's compiled textures hold it. The picture is laid as
trackgen laid it and as it was drawn to be: a third up the inner face, a
third across the top, a third down the back, one repeat every `texture
size` metres (`TrackSurface.textureSize`, runtime only, like the name),
and from right to left on the right of the track so that the lettering
runs forward seen from the road (`RoadGeneration.wallCoordinates`).

**The lettering was a smear.** A board ten metres long was drawn from a
picture 256 texels wide: four centimetres to the texel. `SignArtwork`
makes two things from each sign's picture when the circuit is loaded, for
boards and banners (`MaterialLibrary.isSign`, by how these circuits name
them: `logo…`, `sign…`, the `turn` and `dist` markers and a dozen more)
and for the painted walls:

- *The picture again, four times larger, its edges put back*
  (`enlarged`). Printed artwork is flat colour meeting flat colour. Round
  each point the sixteen nearest texels are sorted into two colours, and a
  point lying between the two is moved toward the nearer, so the edge
  falls where the blur was half way and is a texel and a half wide. Where
  there are not two colours, in a gradient, in a photograph's grain, where
  three colours meet, nothing is moved. Two versions were thrown away:
  taking the two *extreme* texels for the colours drew a dark rim round
  every letter, and taking plain means let the half-covered texels of the
  edge itself pull both colours toward the middle and left the edge soft.
  The colours are means weighted toward the ends.
- *A surface to be printed on* (`surface`), by what the sign is. A
  **board** is sheets butted together, each about half as wide as the
  board is high, with a joint between, not quite flat, with a film of dirt
  the rain has drawn downward. A **banner**, any picture six times as long
  as it is high, is cloth held at eyelets along its hems, billowing a
  little between. A **wall** is cast concrete under the paint: pores, the
  grain of the cast, a joint at each repeat.

All three are matt. A board was first given a satin sheen, and a black
board under a clear sky turned navy blue.

The enlarged artwork is block-compressed and kept in the texture cache
under the picture's own hash, like the original artwork; uncompressed it
was fifty megabytes on Brondehach, which has twenty-three signs. A surface
depends only on the kind of sign and its shape, so all boards of one shape
share one.

`torcs-matgen --sign board.png` writes what the game makes of one picture.

Cost, previous commit against this one, taken alternately, 2880 × 1720:
E-Track 3 7.57 → 7.59 ms, Forza 8.57 → 8.53, Wheel 1 7.59 → 7.64,
Brondehach 7.52 → 7.58, Michigan 7.19 → 7.22; nothing that can be told
from the noise. Loading Brondehach, the circuit with most signs, takes as
long as it did once its signs are in the cache (2.7 to 3.0 s for a whole
tool run, both), and a second longer the first time (4.4 s against 3.4
with the cache empty). A six-car race in the window holds 60.

Not done, and why: the surfaces are subtle from the road, the joints
most visible, the banner's folds a faint shading, and the pores of a
painted wall are sized to the picture, not the wall, so Michigan's wall,
whose picture runs twelve metres, has pores four times the size of
E-Track 3's. Lettering that was drawn soft stays soft: CTD Racing's gold
script on Forza's gantry is sharper by little. A banner is told from a
board by its shape alone. Barriers that are rows of trees or parked cars
are still concrete walls.

### Pit buildings and garages

The original circuits have no pit buildings; the garages are generated,
one to a stall, where the pit model says the cars stop (`PitGeneration`).
A garage was a box: one roller door the whole length of the stall, fifteen
metres of it, in a set made for painted steel plate, with brick over it
and round it and a concrete lid. A row of them read as lock-ups.

A garage is now built as one is, and of sets made for it
(`RecipesPits`):

- Its front is divided into **bays** about five metres wide, three to a
  fifteen-metre stall, with a pier between each and at each end. The
  piers, the sides and the back are *blockwork*: concrete blocks forty
  centimetres by twenty in running bond, painted off-white, greyed in
  drifts, dark in the pores and the raked joints.
- Between the piers, set back a quarter of a metre, a **roller door**
  (*roller-door*): steel laths ten to the metre, each bowed and hooked
  into the next, painted light grey, with the dirt the rain has run down
  them. The set is a metre to the tile and the door is laid from the
  floor, so the laths count up it.
- Over the doors a **band** a metre high (*pit-fascia*): white pressed
  panels, a red stripe along the foot, a dark coping along the top, laid
  once up the band whatever its height. On it, in the middle of the
  garage, its **number**, a figure to a plate (*pit-numbers*): one sheet
  of ten enamel plates, white on dark blue, each plate's quad showing its
  own figure's part of the sheet (`MaterialRecipes.figurePlate`). The
  figures are five dots by seven joined up, so a stroke has round ends
  and a diagonal is a line. They read from left to right as the front is
  looked at, whichever side of the track the pits are on.
- The **roof** comes out a metre and twenty over the lane and shades the
  band and the doors; it is mineral felt in metre strips with a line of
  tar along each lap (*roofing*), seen from the high cameras.
- One garage in three has **a door part raised**, and not the same bay
  each time. Behind it is a room, the same blockwork drawn less than half
  as light, under its own lights and not the sky's. (One in three more is
  in use, with all its doors up: *Pit crews and what they work with*
  below.)

A garage's footprints still stand thirty centimetres apart; the end
piers, the band and the roof run on across the gap, so from the lane the
row is one building. Where the pit model moves the row sideways between
two stalls there is still a step in it.

Cost: a thousand triangles and three draws more on E-Track 3 (306,840
and 571). The frame time could not be told apart from the previous
commit's: taken alternately while the machine was busy with other work,
the four circuits differed by -1.4, -1.7, 0.0 and +1.9 ms, the noise of
that hour and of either sign. A six-car race in the window holds 60, and
starts in 2.8 s once the five sets' encodes are cached (5.3 s the first
time).

Not done: every building is the same white and red, whoever's garage it
is. (The garages are no longer empty: see the next section.)

### Pit crews and what they work with

The garages were built and stood empty. Of every three, one is now **in
use**: all its doors are up, it is one room behind them with its lights
on, and its crew and their kit are in it. The next has one door part
raised with a little under it, and the third is shut
(`PitGeneration.use`). The first garage of the row is the first car's, and
is in use.

**The crew** are solid figures, not pictures on cards: each is built limb
by limb through its joints (`PitFurnishing.figure`), a tube for the suit
from the fork to the collar, one for each arm and each leg, mitred where it
bends, boots, and a helmet, about four hundred triangles. So a figure is
a figure from down the lane as well as from in front of it. There are five
ways of standing: arms at the sides, arms folded, hands on hips, down on
the heels at the tyres, and ready with a wheel gun. Five or six to a
garage: two waiting in the car's doorway, one down at the tyres, one with
the gun, one at the cabinet with his back to the lane, and sometimes one
more at the bench. Heights, the turn of a head and the angle each stands
at vary, and are the same for the same garage every time.

Everybody wears a helmet with its visor down, as a pit lane's rules have
it, and that is as well: a face is the one thing a generated sheet cannot
draw.

They are drawn from one sheet (*pit-crew*), four teams side by side, a
team to a garage in turn: red with white, blue with yellow, black with
orange, white with green. For each team: the helmet with its visor, vents
and the roll at its neck; the top of the suit with a band of the trim
round the chest, panels down the sides, a yoke, a collar, a gathered belt,
a zip, a sponsor's patch, and the team's name across the back as a white
panel of blocks; a sleeve and a leg with the trim down the outside, a
pad on the knee, creases gathered at elbow and knee, a cuff, and a black
glove or a laced boot at the foot of the strip.

**The kit** is one sheet too (*pit-kit*), sixteen cells, a thing to a
cell, and each thing shows its own:

- **tyres** lying in stacks of three and four inside the door: slicks
  edge on, round at the shoulder, with the rubber they have picked up and
  the tyre man's chalk on them, and from above the top one on its wheel,
  five spokes, a centre nut and the maker's name round the sidewall in
  yellow. The front row is in its **blankets**, quilted charcoal piped in
  orange. More stand bare against the back wall;
- a **roller cabinet** out on the floor: seven lacquered drawers with a
  pull to each, pressed sides, a ribbed mat on top with the spanners left
  on it;
- a **bench** along the back, four cabinets under a beech top, with
  flight cases on it and a timing screen on a stand;
- two **gas bottles** inside the outer pier, a **fuel drum** or two with
  the flame in its diamond, an **extinguisher** at each side of the car's
  bay, and a **lever jack** lying ready beside it.

The car's bay, the middle one, is kept clear. Which side has the tyres
and which the bench changes from garage to garage. Where the stalls are
short and a garage is two bays (Brondehach, Ruudskogen), one is the car's
and the other has the tyres at its front and the bench behind them; as
first made, such a garage in use had its doors up on two stacks and a
cabinet.

**The room.** Its floor is a set of its own (*garage-floor*): grey floor
paint over concrete, worn through where feet and trolleys go, the black a
tyre leaves turned on the spot, wiped oil, a saw cut. Its occlusion is
written low, because a floor under a roof sees a doorway's worth of sky:
without that a grey floor indoors was lit as open ground and was the
sky's blue. Each open bay has ceiling lights, cut from the kit sheet and
lit: the generated scenery's instance has its first light channel on
(`TrackSurfaceAssembly.pitLampChannel`), which is how a car's lamps are
lit. Nothing in the renderer lights a room from its ceiling, so the floor
and the walls are also given a little of that light back as a flat term
(`pitLampFill`). It does not rain indoors.

**Where the garages stand.** Two things the open doors showed up, both
older than the crews:

- The pit model counts a stall's distance on from the segment the stall
  before it was in, and where a circuit's segments are shorter than a
  stall that distance runs past the segment's end. The garages held it to
  the segment's length, so they stood at the segments' joins: on
  E-Track 3 eleven metres apart and then sixteen, each third one
  overlapping its neighbour by a bay, and none of them quite where its
  car stops. Shut doors hid it. They are now a stall apart, at the stalls.
- A garage was built level, at the height of its middle. Aalborg's pit
  lane climbs a metre and a half in a stall: one end of each garage stood
  in the air and the other was under the grass, which came up through an
  open floor. A garage now runs with its lane (`PitGeneration.Layout`):
  its floor, doors, band and roof climb with it, uprights stay upright,
  and each garage begins at the height the last ended at. What stands in
  it stands on that floor.

**Cost.** What is in a garage is two draws, its crew and its kit, made a
garage at a time and drawn only within two hundred metres
(`pitContentsDistance`), so away from the pits it costs nothing.
On E-Track 3 fourteen of the twenty garages have something in them:
18,000 triangles of crew and 19,000 of kit in all, 5,200 in the fullest
garage. Facing the row from the start line the frame has 4,600 triangles
and four draws more than the previous commit's; looking down the lane
from the grid, 20,700 and fourteen. The crew throw shadows, standing in
the doorways where the sun comes in; the kit is under the roof's and
throws none.

The frame time could not be told from the previous commit's. Taken
alternately, seven runs a side, on battery with the machine busy, those
views read 11.2 to 12.2 ms, 12.3 to 12.1 (Aalborg) and 11.9 to 12.1,
with single runs on either side anywhere from 6.7 to 15.9: no evidence
of a cost, and no proof there is none. A six-car race in the window
holds 60 with either build and starts in about three seconds with either
(2.8 to 3.0 s, and one slow start each in three); the first start after
the three sets were installed took 6.7 s while they were encoded.

`--frame-cost` has two more switches: `--garage N` looks at the Nth
garage from the lane in front of it (`--from METRES`, `--aside METRES`;
with `--outward`, from there out across the lane at the pit wall), and
with it `--garage-plan` lists the row: each garage's length, how far it
is to the next, how much the lane climbs along it, what lies between the
road and the garages at each stall, and how many triangles stand in the
open garages and at the wall.

Not done: the crew stand where they are. Nobody comes out to a car that
stops, changes its tyres or fills it; a pit stop is still the car alone
in its stall. Which garages are in use does not follow which cars are in
the race: it is every third, beginning with the first. The helmets are
all one shape. The figures are jointed tubes and read as people at the
distance a pit lane is seen from, and as mannequins from a few metres.

### The pit wall and the timing stands

A pit wall is a border of the road whose style is a wall. Six circuits
have one: E-Track 2 and 3, Wheel 1 and Michigan, painted with a sponsor's
name, and Corkscrew and Brondehach, in guard rail. On them it was a box a
metre high and nothing else. The other twelve part their pit lane from
the road with a kerb, a strip of grass or a line, where a car may cross;
a wall drawn there would be one the cars drive through, and they are left
as they are.

**Timing stands.** Each garage in use has its stand at the wall opposite
its middle (`PitFurnishing.timingStand`, placed by
`PitGeneration.standSite`): a platform against the lane side of the wall,
high enough that somebody on a stool sees over it; a desk standing over
the wall's top, its back a board in the team's colours to the track; a
row of four screens on it, facing the crew; a roof on four posts with a
board round its edge; a rail to the lane; steps at one end; three stools,
and three of the crew on them at the screens, facing the track (a new way
of sitting for the figures), one of whom is sometimes on his feet behind.
It climbs with the wall where the lane climbs. A stand is two hundred and
fifty triangles, drawn with its garage's contents and from as far.

It is drawn from a sheet of its own (*pit-stand*), a team to a column as
the crew's is: the roof from above in the team's colour with its name
along it, the board round the roof's edge with three sponsors' names as
blocks, pressed panels with a stripe of the trim, the four screens (two
of times, one of a lap's traces, one of the circuit with the cars on it),
the desk from above with its keyboards and papers, aluminium tread plate,
galvanised steelwork and the white underside of the roof with its light.

**The fence.** Along the top of the wall, from half a stall before the
first garage to half a stall after the last, stands a debris fence a
metre and a half high (`PitGeneration.fence`), open for five metres at
each stand. It is one face, seen through and from both sides, a panel of
its set (*debris-fence*) from post to post: welded mesh in squares, a
rail along the top, two cables through it and one along the foot, half a
post at each edge, galvanised. On E-Track 3 it is 172 triangles. A wall
that is higher than a man's waist, which is Brondehach's two metres of
fence on a rail, takes neither stand nor fence.

Cost, on E-Track 3: seven stands of 248 triangles, the 172 of the fence,
and twenty-one more of the crew, nine thousand triangles, all but the
fence within two hundred metres only. One more draw to a garage in use
and one for the fence.
The stands and those at them cost nothing that could be measured. The
fence does, and is the one thing here that does: it is seen through, and
every pixel it covers is drawn twice. In one binary with the fence on
and off by turns, on E-Track 3 from the start line, the frame was 6.98 ms
without it and 7.20 with it looking down the road (that pair with the
thicker wire it first had), 6.40 and 6.69 looking twenty degrees toward
the wall, and 6.75 and about 7.2 looking sixty degrees at it with the
fence across the picture: a fifth to two fifths of a
millisecond while the pit wall is in view, on the five circuits that
have one, and nothing elsewhere. Drawing it without its depth prepass
did not change that. Its wire was first drawn thirteen millimetres
thick and is now five, which took the look of a trellis off it and up
to a tenth of a millisecond with it. `PitGeneration.Parameters.fenceHeight`
at nought leaves the fence out.

These figures are from the quiet minutes of a machine that was mostly
busy: against the previous commit the same views read 6.7 and 7.2 to
7.3 in such minutes, and anything from 9 to 15 for either in the others.
A six-car race in the window holds 60 with either build.

Not done: a stand is not a thing a car can hit. It is a metre and a half
deep at the wall and the cars' path down the lane is five metres and more
from it, but a driver who steers into one goes through it. Nobody holds a
board out through the fence's opening. The twelve circuits without a pit
wall have neither stands nor fence.

## A field of different cars

A race, a qualifying field and a championship can mix car models. The options
screen offers *Your car*, *Your class* (other cars of the player's class,
nearest in power to weight first; a car alone in its class races the nearest
cars of any class instead) and *Any car*. A field holds up to four models.

- `DrivingContent.opponentCars` holds the further models; `renderScenes` puts
  each after the classic eighteen as seventeen in a row (body, four wheels,
  twelve brake parts), and `FieldCar.model` picks the resources.
- `RaceRuntime` already took one definition per entry; the session builds each
  entry from its own model's parameters.
- The race runtime numbers its cars by **grid slot**, not by entrant, so the
  session keeps the grid it built and maps a published car index back to the
  entrant for its name and model. (Before this, a qualifying-order grid
  labelled the standings by slot.)
- Opponents have names (an invented roster), shown in the standings, the
  results and the championship table, and each their own colours and
  number on the car (see *Liveries*).

## Modes

- **Training** — the single-car practice runtime.
- **Qualifying** — the player runs first; each opponent's run is then
  simulated headless in its own car and at the chosen difficulty, the grid
  fills on the results screen, and *Set Up the Race* carries it into a race.
  An opponent's grid time is its fastest lap, valid or not: the BT policy
  rides the curbs, which the original's rule invalidates on every lap.
- **Race** — from pole, or from the qualifying order or its reverse when the
  same circuit, car and field have qualified.
- **Championship** — a season in one car against the same drivers:
  three, five, eight or all circuits, shortest to longest; points 10, 8, 6, 5,
  4, 3, 2, 1; each race starts in the reverse of the table, so the player
  starts the first round last. The table breaks ties by wins, then best
  finish, then entry order. A round ended from the pause menu is not recorded
  and can be run again. The season is kept in `championship.json`.

**Difficulty** (easy, medium, hard) is a handicap on the robot drivers:
`RaceRuntime.opponentPace` is the share of the throttle they ask for that
they get — 0.78, 0.9, 1. The original has no such setting; easing the throttle
slows a driver on the straights and leaves its lines and braking its own. On
Aalborg a BT lap goes from 87.7 s to more than a second slower at 0.8.

The player's best valid lap per circuit and car is kept in `records.json` and
shown on the circuit, car and options screens, on the HUD, and as "new
personal best" in the results.

## The race screen

The renderer fills the window. Over it: session, lap and position; current,
last, best and record lap; a rev-counter arc with speed, gear, fuel and
damage; the circuit's outline with every car on it; the standings by name;
five start lights for the original's two-second countdown, then "GO!"; and
messages for an invalid lap, penalties and catching up. Escape pauses; the
pause menu has restart, camera, settings and controls as panels over the
paused session, telemetry, end session and quit. V steps the camera.

The HUD reads a copy of the simulation frame refreshed twenty times a second
(and at once on a phase change). The frame itself changes over a hundred
times a second and is not observed: a view that depended on it was rebuilt as
often, on the thread the renderer draws from.

## Sound

`CarSoundModel` (TORCSPresentation) is the original's per-car sound model
(CarSoundData.cpp): engine pitch from engine speed and the car's scale, a
low-pass that opens with revs and smoothed throttle, turbo spool, tyre skid,
road, grass and curb ride from speed, load and the surface under each wheel,
gear changes and impacts. It is stepped at the original's hundred updates a
second. The slip acceleration and tyre reaction are not published by the
simulation; the static wheel load and a zero slip acceleration stand in.

`GameAudio` plays it: looping samples through a rate unit and a low-pass per
voice, the player's engine and the four nearest opponents' (quieter with
distance), one-shots for gears and impacts, beeps for the start lights and
ticks for the menus. The engine sample is the one the car's document names,
from the library's `sounds` folder; where a sample is missing a generated
stand-in (`SyntheticSound`) plays through the same path, so the game is never
silent. One-shot players are started once and only scheduled onto: starting a
player waits for the audio thread's cycle, which showed up as 5% of the main
thread in a profile, and a car scraping a wall now sounds one impact rather
than one per update. Volume is under Settings.

## Verification

- Unit tests: packages, previews and rivals (`ContentLibraryTests`), a
  two-model content load and heterogeneous race entries, the parser
  tolerances (`ShippedContentToleranceTests`), the sound model against the
  original's formulas and the stand-in samples (`CarSoundTests`), the
  championship and lap records (`ChampionshipTests`), the quality governor
  (`QualityGovernorTests`).
- `--screenshot PATH [--screen NAME]` renders a screen offscreen;
  `--autoplay SECONDS [--autoplay-race] [--autoplay-cars N]
  [--autoplay-measure SECONDS]` runs the real window path and reports the
  frame rate. It must be launched as an application (`open build/TORCSMac.app
  --args …`): a bare binary's window is not on screen and never draws.
- `--autoplay SECONDS --autoplay-season` runs a one-round, one-lap
  championship with the robot policy driving the player's car as well: three
  cars of three models on CG Speedway ran to the flag in 60 s at 60 fps, the
  results came up, the classification went into the table by name (10, 8 and
  6 points), the season completed with its champion, and the check removed
  the season it made.
- Driven and looked at in the real window: the menus with the full library,
  the circuit and car screens, a six-car TRB1 race on Brondehach with four
  car models, the championship set-up, table and first round (the player last
  on the grid, names following the grid), and the pause menu.

## Boundaries

- A game controller works the menus (d-pad through a list, south to choose
  or confirm a screen's main action, east to go back, the menu button to
  resume), but the options screens' individual settings and the pause menu's
  other entries still need the keyboard or mouse, and none of it has been
  tried on a physical controller.
- The sound has not been heard by its author: its numbers are tested and its
  graph runs (16 samples loaded, three engine notes in a three-model race),
  but the mix is by calculation.
- Opponents' qualifying is simulated in turn, not in parallel.
- Replays remain open, as in [gameplay](GAMEPLAY.md). Frame rate is in
  [frame rate](FRAME_RATE.md).
