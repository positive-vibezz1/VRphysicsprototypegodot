# Physics Shooter Sandbox

A single-player VR prototype in Godot where the guns are simulated, not animated. The firing pin has to hit the primer
hard enough to set it off, the recoil is the reaction to simulated powder gas pushing the bullet, and the weight and
handling come from physics hands holding real rigid bodies. Everything else in the sandbox (the player's body, climbing,
the grapple, sound, air and water) follows the same rule: real units, real equations, forces instead of scripted motion.

**Status:** an early prototype and test range, not a game. VR only, single-player, one level. Developed and played on a
Steam Frame streamed from a Windows PC through SteamVR.

---

## Contents

- [What's in the demo](#whats-in-the-demo)
- [Technology](#technology)
- [How it works](#how-it-works)
- [Requirements](#requirements)
- [Getting started](#getting-started)
- [Install on Steam Frame](#install-on-steam-frame)
- [Install on Quest 3](#install-on-quest-3)
- [Controls](#controls)
- [Adding things](#adding-things)
- [Debug log and session logs](#debug-log-and-session-logs)
- [Tests](#tests)
- [Tools](#tools)
- [Project structure](#project-structure)
- [Known limitations](#known-limitations)
- [Credits and license](#credits-and-license)

---

## What's in the demo

The main scene is the test range, `sandbox/range.tscn`.

| | |
|---|---|
| **Pistol** | 9×19 mm, short recoil, 114 mm barrel, 17-round magazine, semi-auto. Hammer-fired. |
| **AR** | 5.56×45 mm, direct-impingement gas system, 368 mm barrel, 30-round magazine. Semi, 3-round burst, full auto and safe. Two-handed, with a stock that braces on your shoulder. |
| **Targets** | Steel plates at 5, 10, 25 and 50 m that flash when hit and swing when pushed by a hand or a gun, a spinner a rifle takes over the top, a swinging plate, a plate rack that resets itself, a skip shot off an angled plate into a gong, a plate behind 2 m of water, a damageable dummy, a paper target, and crates and cans to knock around. |
| **Shot readout** | A panel on the table shows the last shot's muzzle velocity, peak chamber pressure, time in the bore, recoil impulse and firing-pin energy, or why it misfired. |
| **Media boxes** | A box of water and a box of thin air, to hear and feel what they do to sound, drag and buoyancy. |
| **Shooting course** | The building east of the table is a timed run over three floors, dark inside but for hanging lamps that swing, throw moving shadows and can be shot out. Walk through START, wind through the ground floor, go up a ramp, jump a gap in the floor, vault a wall, climb a ladder and cross a broken catwalk to FINISH on the balcony. On the way there are 9 dummies, 3 plates, a swinger and a plate rack: each one left standing adds 3 s, and the best score is kept. |
| **Movement** | A parkour course, plus an 11-section timed movement trial west of the range (sprint, slalom, steps, jumps, swing jump, ladder and bars, rock wall, grapple swing, grapple haul, drop, wade). |
| **Gear on your body** | Holsters at both hips and behind both shoulders that hand the gun to a hand squeezed over them, and a magazine pouch at the belt buckle. |
| **Bullet time** | Slows the world to 10% on a rechargeable meter. |

The guns are stylized sci-fi models built from CSG in code (see [Tools](#tools)).

## Technology

| | |
|---|---|
| **Engine** | [Godot](https://godotengine.org/) 4.7.2, standard build (no .NET) |
| **Language** | GDScript only, statically typed (untyped declarations are errors) |
| **Physics** | Jolt Physics (built into Godot 4.4+), 90 Hz default, retuned to the headset's refresh rate at startup |
| **XR** | OpenXR core, no vendor-specific APIs. Action map with native bindings for the Steam Frame controllers, Oculus Touch and the Khronos generic controller |
| **Renderer** | Forward+ on Windows, for traced bounced light in the shooting course. Mobile everywhere else, so the standalone builds stay possible. 2× MSAA, ETC2/ASTC texture compression |
| **Audio** | Procedural: modal synthesis and a sound propagation model, no recorded samples |
| **Tests** | [GUT](https://github.com/bitwes/Gut) 9.7.1, run headless |

## How it works

Everything uses SI units (meters, kilograms, seconds, newtons, pascals) and real data: cartridge dimensions and
masses, spring rates, material densities. Tuned constants carry a comment with their source or reasoning.

### Firing chain

`weapons/parts/fire_control.gd`

Trigger → sear → hammer driven by its mainspring → firing pin → primer. These parts weigh grams and move in about a
millisecond, far shorter than one 11 ms physics tick, so they are integrated in GDScript in 50 µs sub-steps with the real
spring torque. The pin strike is an elastic collision between hammer and pin. The primer only fires when the pin's
impact energy is above the cartridge's ball-drop sensitivity threshold (a linear chance between its no-fire and
all-fire energies), so light strikes and duds happen. A misfire is cleared by racking the gun.

### Interior ballistics and recoil

`ballistics/gas_sim.gd`, `weapons/parts/cartridge_spec.gd`

When the primer fires, `GasSim` integrates the shot in 5 µs sub-steps:

- Powder burns by **Vieille's law**; **Résal's energy balance** with the **Noble-Abel equation of state** gives the mean
  gas pressure, and the **Lagrange gradient** splits it into base and breech pressure.
- After the bullet leaves, the barrel blows down isentropically through the muzzle with **choked flow**.
- On the AR, gas tapped at the **gas port** pushes the bolt carrier through its key until the vents uncover.

The result is a muzzle velocity, a pressure curve and a **breech impulse**, which always equals the bullet's momentum
plus the gas's (a test checks this). That impulse goes into the slide or bolt and the frame. Everything after that
comes out of Jolt: the recoil spring, the stops, the joints, the hand holding the frame. There is no scripted kick.
Tests hold the numbers to published data: about 340–390 m/s and 170–240 MPa for 9 mm, 850–930 m/s, 350–440 MPa and
about 6 N·s of free recoil for 5.56 mm.

### Guns as rigid bodies

`weapons/gun.gd`, `weapons/parts/`

Frame, slide or bolt carrier, charging handle and magazine are separate `RigidBody3D`s held by joints with limits.
Springs are forces with real rates. `Rail` handles fast stops: Jolt only enforces a joint limit once a part is past it,
so a bolt arriving at 8 m/s is slowed to land on its stop with equal and opposite impulses on bolt and frame, which is
what makes the frame kick. The cycle (extract, eject, strip a round, feed, lock back on empty) runs off the bolt's
actual travel. A magazine's mass follows its round count, so a full one is heavier.

### Bullets, casings and damage

`ballistics/`

Bullets and casings are pooled `RigidBody3D`s (32 bullets, 48 casings, 64 bullet holes, nothing spawned after startup)
with real mass and continuous collision detection, since a rifle bullet covers about 10 m per tick. A bullet does its
own quadratic drag for whatever it flew through since the last tick. On a hit, Jolt hands its momentum to the target,
and the kinetic energy the contact took out of it becomes damage (`Ballistics.bullet_hit` → `Dummy`), so distance,
cartridge and glancing angle all matter. A bullet that comes out of a contact with 70% of its speed only grazed what it
hit, at about 15° or less, and flies on, so shots skip off the floor and off angled steel. The dummy stands on sprung
joints, so it falls over and gets back up through physics.

Spent cases and live rounds thrown out by racking bounce off the world, targets, hands, guns, magazines and each other,
and lie where they land until the pool needs them again. A dropped magazine lands on other magazines and brass too.

### Physics hands

`player/physics_hand.gd`, `player/grab_point.gd`

Hands are `RigidBody3D`s pulled toward the tracked controller pose by a PD controller with capped force and torque,
never parented to the controller. Damping follows the carried mass and stiffness is capped to what the tick rate can
integrate, so the hand is stable from an empty palm to a loaded rifle. A grabbed object hangs on a joint, so its weight
sags the hand and its recoil throws it.

- `GrabPoint` markers define where a hand can hold: `SNAP` (firing grips, loose magazines), `SUPPORT` (a second hand
  on a held gun, like the AR's handguard) and `PIN` (a moving part held where it was touched, like a slide).
- Two-handed: the AR stock braces against a shoulder collider, which only collides while the gun points within 60° of
  your view, so a rifle swung over the shoulder passes through.
- Remote grab: point at a gun or magazine up to 1.5 m away and grip to pull it to your hand.
- Hand models are the CC0 gloves from Godot XR Tools (see [Credits](#credits-and-license)).

### Player body and movement

`player/player.gd`, `player/grapple.gd`

The player is an 80 kg `RigidBody3D` with rotation locked, moved only by capped forces. Speeding up comes from the leg
force, stopping from a stronger brake force, and both from the mass, so you have momentum. The legs are a spring on a
ray that steps up small steps and soaks up landings. Smooth movement and smooth turning only (turning rotates the play
space around your head), no teleport or snap turn.

- **Jump** higher by swinging your arms up as you jump.
- **Climb**: grip a ladder, pipe, red ledge lip or rock crevice and the hand freezes there; each arm pulls the body
  back toward where you took hold.
- **Mantle**: jump while gripping a ledge to be hauled up and over.
- **Grapple**: an empty hand shows a dot where the cable would catch; pull the trigger to fire it. The cable only
  pulls, you swing on it under your own weight, and pulling your arm back hauls you in. Letting go keeps your speed.

### Holsters and magazine pouch

`player/body_spot.gd`, `player/holster.gd`, `player/mag_pouch.gd`

Nothing tracks the torso, so body spots follow the head's yaw lazily, within a neck's twist. Let go of a gun's grip at
either hip or behind either shoulder and it holsters (frozen and carried with you until you grab it again). Squeeze an
empty hand anywhere within 20 cm of a holster and the gun in it snaps into that hand, with a tick in the controller as
the hand gets there, since a grip at the hip or behind the shoulder can't be seen. Squeeze an empty hand at the belt
buckle to draw a full magazine for the gun in your other hand: each gun's `MagWell` names the magazine that fits it.
Drawn magazines are pooled per kind, so the body count stays bounded. Spots exist on both sides, so the setup works left- or right-handed.

### Air, water and drag

`audio/medium.gd`, `audio/medium_volume.gd`, `ballistics/fluid_drag.gd`

A `Medium` resource holds density, speed of sound and absorption. `Medium.ambient` is the air everywhere
(`audio/air_medium.tres`), and a `MediumVolume` box is anything else, such as the water and thin air boxes. It's the one
source of truth: `MediumVolume.medium_at(point)` answers what's at any point. `FluidDrag` gives every moving rigid body
quadratic drag and buoyancy from that density, sized from its collision shapes. Engine linear damping is off, so this is
the only thing slowing a body in flight.

### Sound

`audio/`

All sound is generated from the physics event that caused it.

- **Impacts** (`ImpactSound`, `SurfaceSound`): a hit's energy (half the contact impulse times the closing speed) sets
  the volume, the ringing body's mass sets the pitch, and the Hertzian contact time from both materials' stiffness sets
  how bright it is. Surfaces ring by modal synthesis, baked into takes at startup: thin metal plates, heavy fixed steel
  bars, guns (damped clusters with loose parts rattling), brass, wood, concrete, water, soft and hand.
- **Gunshots** (`GunshotSound`): each gun's report is baked from the energy of its muzzle gas by blast scaling and its
  bullet's Mach number, so the rifle comes out bigger and lower than the pistol without being told to.
- **Propagation** (`Acoustics`): each sound is traced once when it starts: travel delay, high-frequency absorption by
  the media, transmission across boundaries by acoustic impedance, through walls by the mass law or around them by
  Maekawa's barrier chart, and mirror-image echoes for loud sounds. One ray per tick around the listener sets the
  reverb from Eyring's reverberation time.
- **Mechanism** (`Ballistics.play_click`): a magazine catch, a selector detent, a bolt release and a hammer falling on
  an empty chamber are small steel parts ringing the whole gun, with the part's energy and mass, like any other hit.
- **Voices** (`Sounds`): 16 pooled voices, and the quietest gives way when they run out.

### Bullet time

`player/bullet_time.gd`

Sets `Engine.time_scale`, which keeps ticks at the same real rate with a shorter `delta`, so the physics gets finer
rather than choppier and every equation still runs on its own time step. A bullet still leaves at full speed; you just
see more of it. Your hands stay on the controllers in real time and hand their extra motion to whatever they hold as a
rigid velocity change, so recoil and weight stay full size. Sound slows down to 30% at most.

### Collision layers

| Layer | Use | Layer | Use |
|---|---|---|---|
| 1 | World | 7 | Bullet |
| 2 | Player | 8 | Casing |
| 3 | Hand | 9 | Shoulder |
| 4 | Gun frame | 10 | Target |
| 5 | Moving gun part | 11 | Climbable |
| 6 | Magazine | 12 | Grapple target |

## Requirements

- **Godot 4.7.2**, standard build (not .NET). On Windows, also keep the `_console.exe` next to the editor for
  command-line runs.
- **A PC VR setup with an OpenXR runtime.** Developed on **SteamVR** with a **Steam Frame** streamed from the PC. SteamVR
  must be running and set as the active OpenXR runtime.
- **Quest 3 over Link, Air Link or Steam Link** should work through the Oculus Touch bindings but hasn't been tested.
- A Vulkan-capable GPU.
- Windows is the only platform it has been run on.

There's no flat-screen mode: the game needs a headset.

## Getting started

```sh
git clone https://github.com/positive-vibezz1/VRphysicsprototypegodot.git
cd VRphysicsprototypegodot
```

Set `GODOT` to your Godot console executable, for example:

```sh
# Git Bash
GODOT="/d/godot/Godot_v4.7.2-stable_win64_console.exe"
```

```powershell
# PowerShell (prefix each call below with &)
$GODOT = "D:\godot\Godot_v4.7.2-stable_win64_console.exe"
```

**Import once after cloning or pulling.** The `.godot/` cache isn't committed, and scripts that use a `class_name` from
another script won't parse until it's rebuilt:

```sh
$GODOT --headless --xr-mode off --path . --import
```

Then, with SteamVR running and the headset connected:

| Task | Command |
|---|---|
| Run the game | `$GODOT --path .` |
| Run without the debug log | `$GODOT --path . -- --no-log` |
| Open the editor | `$GODOT --path . -e` (then F5 to play) |
| Check one script for parse errors | `$GODOT --headless --xr-mode off --path . --check-only --script res://path/to/file.gd` |
| Build a Windows app (needs the export templates; keep the `.pck` next to the `.exe`) | `mkdir -p build/windows && $GODOT --headless --xr-mode off --path . --export-release "Windows" build/windows/physics_shooter.exe` |

Always pass `--xr-mode off` to headless runs, or Godot starts SteamVR and hangs.

## Install on Steam Frame

The game can also run on the headset with no PC, as a native Linux ARM64 app.

**Once, to set up:**

1. Install the export templates: in the Godot editor, **Editor > Manage Export Templates > Download and Install**.
2. Install **SteamOS Devkit Client** on the PC with this link: `steam://install/943760`.
3. On the headset, turn on **Settings > System > Developer Mode**, then choose **Settings > Developer > Pair new host**.
4. In Devkit Client, open the **Devkits** tab, click **Register** next to the Frame and confirm on the headset.

**For each build:**

```sh
mkdir -p build/steam_frame
$GODOT --headless --xr-mode off --path . --export-release "Steam Frame" build/steam_frame/physics_shooter.arm64
```

Use `--export-debug` instead to keep the debug log, which saves to `user://session_logs/` on the headset, at some cost
in speed.

Then connect in Devkit Client with **Connect to devkit by IP**, using `frame` or the hostname you gave the headset, and
fill in **Title Upload**:

| Field | Value |
|---|---|
| Name | `Physics_Shooter_Sandbox` (no spaces allowed) |
| Local Folder | the full path to `build/steam_frame` |
| Start Command | `./physics_shooter.arm64` |
| Runtime | **Steam Linux Runtime 4.0 ARM64** |

Click **Upload**, then **Start**. After that it's on the headset under **Library > Non-Steam > Devkit Game:
Physics_Shooter_Sandbox**.

Valve's guide names a Sniper runtime, but Devkit Client's Sniper option runs x86 under emulation, where this app fails with
"Invalid or Unsupported elf file". Its changelog says the ARM64 Sniper was retired for 4.0 ARM64.

See Valve's guides to [loading games](https://partner.steamgames.com/doc/steamhardware/steamframe/loadgames) and
[Godot on Steam Frame](https://partner.steamgames.com/doc/steamframe/engines/godot).

## Install on Quest 3

The game can also run on a Quest 3 with no PC, as an Android app. This build hasn't been run on a Quest yet.

**Once, to set up the PC:**

1. Install JDK 17 and set **Java SDK Path** to it in **Editor Settings > Export > Android**.
2. Install the Android SDK in the folder set as **Android SDK Path**, with `platform-tools`, `build-tools/36.1.0`,
   `platforms/android-36` and `ndk/29.0.14206865`.
3. Copy `addons/godotopenxrvendors` from `godotopenxrvendorsaddon.zip` in the
   [Godot OpenXR Vendors 5.1.0 release](https://github.com/GodotVR/godot_openxr_vendors/releases/tag/5.1.0-stable) into
   `addons/`, then import. It's 82 MB, so it isn't in the repo, and only the Quest build includes it.

**For each build,** signing with Godot's debug key, which is fine for installing on your own headset:

```sh
mkdir -p build/quest
GRADLE_OPTS="-Dorg.gradle.daemon=false" GODOT_ANDROID_KEYSTORE_RELEASE_PATH="$APPDATA/Godot/keystores/debug.keystore" GODOT_ANDROID_KEYSTORE_RELEASE_USER=androiddebugkey GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD=android $GODOT --headless --xr-mode off --path . --install-android-build-template --export-release "Quest" build/quest/physics_shooter.apk
```

Then turn on developer mode for the Quest, connect it by USB, allow USB debugging in the headset and run:

```sh
adb install -r build/quest/physics_shooter.apk
```

It's on the headset under **Library > Unknown Sources**.

## Controls

The controls for the controller you're holding are shown on the table at the range.

**Both controllers**

| Action | Input |
|---|---|
| Grab, climb | Grip |
| Remote grab | Point at a gun or mag within 1.5 m, then grip |
| Fire | Trigger on a held gun |
| Rack | Free hand on the slide or charging handle |
| Draw a magazine | Gun in one hand, grip the other at your belt buckle |
| Holster, draw | Let go of a gun at either hip or behind either shoulder; grip over it to draw |
| Mantle | Jump while gripping a ledge |
| Grapple | Trigger on an empty hand when the dot shows, pull your arm back to haul |

**Steam Frame** (face buttons A, B, X, Y are all on the right controller; the left has a D-pad)

| Action | Input |
|---|---|
| Move / run | Left stick; L3 or L1 toggles running |
| Turn / jump | Right stick; R3, R1 or flick up to jump |
| Drop magazine | A or D-pad down |
| Fire mode | B or D-pad right |
| Bolt release | X or D-pad left |
| Bullet time | Y or D-pad up (the bar on your left hand is the meter) |
| Reset the range | Menu |
| Adjust where your hands sit | Hold View with an empty left hand |

**Oculus Touch**

| Action | Input |
|---|---|
| Move / run | Left stick; click toggles running |
| Turn / jump | Right stick; click or flick up to jump |
| Drop magazine | A or X |
| Fire mode, or bolt release when locked back | B or Y |
| Bullet time | Y |
| Reset the range | Menu |
| Adjust where your hands sit | Hold Y with an empty left hand |

Bindings live in `openxr_action_map.tres`, one per interaction profile. A new action needs a binding in each profile
and a line in the controls text in `sandbox/range.gd`.

## Adding things

Most things find each other, so adding one is a scene and a line in the range, not code.

### A gun

1. **Copy a gun folder** to `weapons/<name>/`: `weapons/pistol/` for a hammer-fired short recoil gun, `weapons/ar/` for a
   gas gun with a charging handle. `Gun` looks its parts up by name, so keep these:

   | Node | What it is |
   |---|---|
   | `Frame` | `RigidBody3D` on layer 4, with the collision shapes |
   | `Bolt` | `RigidBody3D` on layer 5: the slide or bolt carrier |
   | `Rail` | `SliderJoint3D` from `Frame` to `Bolt`, at the bolt's rest position |
   | `FireControl` | trigger, sear, hammer and pin (`weapons/parts/fire_control.gd`) |
   | `Frame/MagWell` | where the magazine seats, with its `Mouth` shape below it |
   | `Frame/Muzzle/Flash`, `Bolt/EjectionPort` | where the bullet and the cases leave |
   | `Frame/Grip` | the firing grip, a `GrabPoint` |
   | `ChargingHandle`, `HandleRail` | optional, as on the AR |

   Any other `GrabPoint` on the frame, bolt or handle becomes a spot for the second hand: `SUPPORT` to steady the gun,
   `PIN` to rack a part.
2. **Set the numbers in the inspector.** Everything tunable is an export with a comment on where its value comes from:
   barrel length, bolt travel, recoil spring, ejection and feed points on the root, pull weight, mainspring and fire
   modes on `FireControl`, and a `GasPortSpec` on the root for a gas gun. Use real ones. Masses are the bodies' own.
3. **Cartridge:** pick a `CartridgeSpec` in `weapons/parts/`, or duplicate one for a new caliber. Run the tests after:
   `test_gas_sim.gd` shows how to hold a new one to published velocity and pressure.
4. **Magazine:** duplicate `weapons/parts/magazine_9mm.tscn`, set its cartridge, capacity, empty mass and shape, and set
   it as `magazine_scene` on the gun's `MagWell`. That one export is what makes it fit the gun and come out of the belt
   pouch for it. Its origin is the top of the magazine.
5. **Models:** add `_bake` lines for the new parts in `tools/build_gun_models.gd` and run it, or use any mesh.
6. **Put it in `sandbox/range.tscn`.** The shot readout, hands, holsters, pouch, sound and drag need nothing more.
   `tests/test_gun_contract.gd` finds every gun scene under `weapons/` and checks that it has its parts, takes its
   magazine, fires, cycles and locks back on empty. Add it to `SCENES` in `tools/render_guns.gd` to render it.

### A target

Put `sandbox/target.gd` (`Target`) on a `RigidBody3D` on layer 10 whose mask includes the bullet layer (7). It counts
hits, emits `hit(energy)` and lights up its `flash_mesh`. Add an `ImpactSound` child so it rings. From there:

- **Hang it or stand it** with a joint to a `StaticBody3D`, as `steel_target.tscn`, `spinner.tscn` and `plate_rack.tscn`
  do. Hinge limits are the stops, and a hinge motor is a reset.
- **Drive it** with forces from `_physics_process`, as `swinger.gd` does.
- **Give it health** by turning the energy into damage, as `dummy.gd` does.

To put one in the shooting course, add it to `sandbox/block_course.tscn`: the run counts every `Target` and `Dummy`
under it.

The course building is made of `parkour_block` boxes, each just a size and a place, so a room is a few more of them.
`sandbox/hanging_lamp.tscn` is a lamp for anywhere, a rigid body on a pin with a light in it and a `cord_length`.
Indoors is dark because a `ReflectionProbe` set to interior shuts the sky's ambient light out of its box.

What the lamps' light does after it lands depends on the renderer:

- **On Windows (Forward+)** a `VoxelGI` traces it: the building's walls and floors are baked into voxels, and each
  frame cones are traced through them from the lamps as they are, so a swinging lamp's bounce swings and a shot out
  lamp's bounce goes. Godot has no hardware ray tracing, and this is its closest real-time thing to it. After moving
  or adding a block in the building, bake again: `$GODOT --xr-mode off --path . -s res://tools/bake_course_light.gd`
  It only runs while your head is inside the building: seen from outside in a headset, it painted ghost images over
  walls.
- **On the standalone builds (Mobile)** it's faked: the same dim light from all sides, in proportion to how many lamps
  are still lit (`fake_bounce` on the course).

To run Windows on the Mobile renderer too, start with `--rendering-method mobile`, or delete
`renderer/rendering_method.windows` from `project.godot`.

### A prop

Instance or duplicate `sandbox/props/crate.tscn` or `can.tscn`: a `RigidBody3D` on layer 10 with mask 591 (world, player,
hand, gun frame, bullet, target), a real mass, and an `ImpactSound` child that says what it's made of. Drag and buoyancy
come from its collision shapes.

### World, media and sound

| To add | Do this |
|---|---|
| A wall, floor or block | `StaticBody3D` on layer 1, with `metadata/surface` set to a `Sounds.Surface` (none is concrete). Add layer 11 to make it climbable and 12 to let the grapple catch it |
| Water, thin air or any other medium | A `MediumVolume` box with a `Medium` resource (`audio/*_medium.tres`) |
| A material that sounds different | A `SurfaceSound` resource in `audio/`, a name in `Sounds.Surface` and its path in `Sounds.SURFACE_PATHS` |
| A button | An action in `openxr_action_map.tres` with a binding in each profile, and a line in the controls text in `sandbox/range.gd` |

## Debug log and session logs

`sandbox/debug_log.gd`, `sandbox/console_file.gd`

The game prints tuning numbers to the console, one line per event (never per tick), tagged by channel: `gun`, `recoil`,
`hit`, `hand`, `player`, `grapple`, `dummy`, `sound`, `time`, `trial` and `game`. Each line starts with real seconds
since startup, and lines printed in bullet time show the time scale.

- **F9** in the game window turns it on and off. `-- --no-log` starts it off. It's always off in headless runs.
- **Every game run saves its whole console** to `logs/session_<date>_<time>.log` in the project folder (the folder is
  gitignored). An exported build writes to `user://session_logs/` instead. The file is written as it goes, so it's whole
  even if the game is killed.
- **Time trial:** the `trial` channel logs the movement tuning a run starts with, a split per checkpoint with how the
  body got through it, and a `csv` line per finished run, so runs before and after a movement change can be compared.
  Best times are kept in `user://time_trial.cfg`. Times are world time, so bullet time doesn't cost you on the clock.

## Tests

GUT tests live in `tests/` (`test_<thing>.gd`) and cover the physics: gas sim against published cartridge data, momentum
conservation, primer threshold, the gun cycle and fire control, ricochets, drag and buoyancy, acoustics and sound, hands,
holsters and mag pouch, player movement, bullet time, the dummy and the other targets, and the range and time trial
scenes. `test_gun_contract.gd` runs on every gun scene it finds under `weapons/`, so a new gun is covered as it's added.

```sh
$GODOT --headless --xr-mode off --fixed-fps 90 --max-fps 900 --path . -s res://addons/gut/gut_cmdln.gd -gdir=res://tests -ginclude_subdirs -gexit
```

This runs physics at about 10× real speed and takes well under a minute. About 1 run in 20 fails on a "Jolt Physics job
system exceeded" warning, seen only at that speed; run it again (or run that test file alone) to confirm.

A change counts as verified when the import shows no script errors and all tests pass. Anything that changes feel or
handling also needs a headset test.

## Tools

Scripts in `tools/` aren't used by the game. They need a window, so run them without `--headless`.

| Task | Command |
|---|---|
| Rebuild the gun models after editing `tools/build_gun_models.gd` | `$GODOT --xr-mode off --path . -s res://tools/build_gun_models.gd` |
| Render the guns to a PNG contact sheet | `$GODOT --xr-mode off --resolution 1600x1000 --path . -s res://tools/render_guns.gd -- <absolute out dir> [open] [zoom=x,y,z,width]` |

| Render the range to PNGs, from the table and from above | `$GODOT --xr-mode off --resolution 1600x1000 --path . -s res://tools/render_range.gd -- <absolute out dir>` |

`build_gun_models.gd` builds each gun from CSG solids and bakes one mesh per moving part to `.res` files. `open` in the
render tool shows the actions pulled back; `zoom=` sets the close-up.

## Project structure

```
player/          XR rig: player body and movement, physics hands, grapple, grab points,
                 holsters and mag pouch, bullet time, hand models
weapons/
  gun.gd         one firearm: frame, bolt, fire control, magazine, cycle
  parts/         fire control, rail, mag well, magazines, cartridge specs, materials
  pistol/        pistol scene and baked models
  ar/            AR scene and baked models
ballistics/      gas sim, bullets, casings, pools, fluid drag
audio/           surface sounds, impact and gunshot sound, voice pool, media, acoustics
sandbox/         test range (main scene), targets (Target, steel, spinner, swinger, plate rack,
                 gong, dummy), props/, the indoor shooting course (block_course, shoot_course,
                 hanging_lamp), parkour course, time trial, debug log
tests/           GUT tests
tools/           gun model builder and render tools
addons/gut/      GUT test framework
openxr_action_map.tres   controller bindings
CLAUDE.md        engineering rules and conventions for this project
```

Conventions (full list in [CLAUDE.md](CLAUDE.md)): each scene sits next to its script with `snake_case` names; static
types everywhere; tunables are `@export` vars; shared data such as cartridge specs are custom `Resource`s; rigid bodies
are moved only by forces, impulses and joints; nothing is allocated in per-tick code; anything spawned is pooled.

## Known limitations

- **VR only, single-player, one test range.** No flat-screen mode, multiplayer, menus or game loop yet.
- **Tested only on a Steam Frame streamed through SteamVR on Windows.** The
  [standalone Steam Frame build](#install-on-steam-frame) starts on the headset, but nobody has reported how it plays yet. The
  [Quest 3 build](#install-on-quest-3) hasn't been run on a Quest yet.
- **Feel needs a headset.** Tests cover the math, but handling and recoil feel have only been judged by playtesting.
- **On Oculus Touch, the left Y button is shared** by bullet time and the left hand's fire mode / bolt release, so with
  a gun in the left hand one press does both.
- **Jolt's 47 rad/s spin limit** stays at its default (raising it tears a free gun's slide off), so in bullet time a
  very fast wrist falls behind the controller and then catches up.
- **Bounced light is only in the shooting course**, and on Windows it leaks a little through walls thinner than its
  20 cm voxels. Light everywhere else is direct only.
- **Continuous collision may miss very thin colliders** at rifle speeds.
- **A pooled casing keeps the size of its first cartridge** for drag and buoyancy, which only shows in water.
- **Test flake:** the Jolt job-system warning above fails about 1 full test run in 20.

## Credits and license

This project's own code and assets are released into the public domain under [the Unlicense](LICENSE). Anyone can
copy, modify, publish, use, compile, sell or distribute them, for any purpose and by any means, without asking and
without giving credit.

Third-party parts keep their own licenses:

- Hand models, finger animations and glove textures: from [Godot XR Tools](https://github.com/GodotVR/godot-xr-tools)
  4.5.2, by DigitalN8m4r3 (Miodrag Sejic), made with MakeHuman, released under **CC0** (also public domain). See
  `player/hands/README.md` and `player/hands/License.md`.
- [GUT](https://github.com/bitwes/Gut) by Butch Wesley, **MIT** license, in `addons/gut/`. If you redistribute GUT,
  keep its license notice.
- Built with [Godot Engine](https://godotengine.org/) (MIT) and Jolt Physics (MIT). An exported game includes Godot,
  whose license asks for its notice to be included somewhere, such as a credits screen.
