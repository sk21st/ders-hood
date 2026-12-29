# Ders Hood

Published repository: [sk21st/ders-hood](https://github.com/sk21st/ders-hood).
Run [Loader.lua](Loader.lua), or use:

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/sk21st/ders-hood/main/DersHood.lua?v=" .. os.time()))()
```

This fetches the currently published main-branch version with a cache-busting
query. Future changes are verified and uploaded before completion, following
[AGENTS.md](AGENTS.md). An upload failure must be reported rather than claiming
the loader is updated.

The published root script is an obfuscated release build. The readable
`DersHood.lua` stays on S's PC; the local `release/DersHood.lua` is the exact
artifact published at the repository root. `release/manifest.json` records its
provider, settings, source/artifact hashes, and verification results. Older
GitHub commits still contain the earlier readable source.

The release uses Prometheus Playground's `Minify` preset: renamed locals and
removed comments, with no runtime virtualization. This gives less concealment
than the previous `Weak` VM preset and avoids its interpreter overhead.
Status labels also update only when their text changes; transitions remain
immediate and firing, aiming, movement, and reload timing are unchanged.

`DersHood.lua` is the self-contained hub. `Fly.lua` also remains available as a
standalone flight script. The main hub requires the client-side Drawing API.
It embeds the same flight implementation as `Fly.lua`; no runtime file loader,
key service, or external download is required.

Scroll inside the panel to reach all controls. Drag its title to reposition it.
The separate Hide/Show button remains visible when the panel is hidden.

The monochrome UI uses the Soveresque website's charcoal surfaces, pale text,
muted key boxes, thin outlines, and light active controls with dark text.
The header includes its six-part mark and Soveresque wordmark. Colors come from
[the website styles](https://github.com/sk21st/Soveresque/blob/main/app/base.css);
the logo is embedded as 28-pixel GUI geometry from
[the website SVG](https://github.com/sk21st/Soveresque/blob/main/public/soveresque-mark.svg),
so it needs no image asset upload, file loader, or network request.

Motion follows [the website's transitions](https://github.com/sk21st/Soveresque/blob/main/app/globals.css):
a 300 ms fade and 7-pixel entrance, a 155 ms fade and 4-pixel exit, and 180 ms
hover, color, and press feedback. Buttons shrink to 97.5% while pressed.
Roblox's Quart.Out easing approximates the site's custom editorial curve.
Dragging stays direct; animation offsets never change the saved panel position.
Rapid visibility changes cancel the previous transition. Roblox's Reduce Motion
setting removes these transitions and press scaling, including effects already
in progress. Unload cancels active tweens and disconnects their callbacks.

Click the key box beside a feature, then press a keyboard key, RMB, or MMB to
assign it. Escape cancels; Backspace or Delete clears the binding. An `In use`
message means another control already has that binding; choose another key.
Bindings save automatically when the executor's file APIs are available.
They pause while typing, using the game menu, or choosing a new binding.

Default bindings: ESP F1, names F2, Auto Kill F3, Aimlock F4, fly F, void T,
Rapid Fire F5, Auto Reload F6, Reload Void F7, Combat Move F8, Performance F10, hide/show Right Ctrl,
and unload End. The separate **Hold to aim** binding
defaults to RMB. Aimlock must be enabled before holding that binding to aim.
The controls below describe these defaults; assigned keys replace them.

- **Player ESP** controls 12-edge player boxes and username tags. Boxes are
  calculated from R6/R15 body parts; weapons, accessories and effects are excluded.
- **Show Names** controls tags separately from boxes.
- **Performance** selects automatically on each run: XENO uses the optimized
  profile; other executors, including an unknown executor, use Normal. F10 or
  the panel toggle overrides the profile for this run. Both profiles preserve
  full-rate ESP, exact coordinates, names, UI motion, and combat timing.
  Both skip unchanged Drawing writes and compute exact body bounds using one
  transform per limb instead of eight corner transforms. XENO additionally
  caches direct body-part membership, invalidates it on parts entering/leaving,
  and reduces idle aim-callback reads while checking again before due shots.
  Positions, sizes and body-part names remain checked every ESP frame. Respawn,
  profile changes, player departure and unload clear the cached listeners.
- **Rapid Fire** starts ON every time the hub runs. Hold left-click to repeat
  normal Tool activation; release to stop. **Fire interval (ms)** defaults to
  20 ms and accepts 20–200 ms, with minus/plus controls and automatic saving.
  Lower numbers request faster repeats. The 20 ms preset targets 50 attempts
  per second, limited to one attempt per rendered frame with no catch-up burst.
  A deadline-based scheduler avoids rounding each interval up to a whole number
  of frames. New trigger presses start fresh repeat windows. This mode repeats
  shots without selecting a target or moving the camera.
  UI clicks, typing, menus, binding capture, and focus loss stop the repeater.
  The equipped gun's readiness, cooldown, and ammo still apply. Auto Kill uses
  the selected attempt interval while Rapid Fire is ON and 100 ms when OFF.
- **Auto Reload** starts ON every time the hub runs. An empty equipped gun
  requests the game's normal reload on the next eligible frame. Requests are
  shared with Auto Kill, respect an active reload, and retry at most once every
  three seconds. Turning this OFF also disables Auto Kill's reload requests.
  This is immediate reload requesting; the game controls refill timing.
  While parked between Auto Kill firing windows, a partially filled gun may
  also reload if its slowest measured reload plus a margin fits the remaining
  known wait. Timings are learned from completed reload requests on that exact
  gun during this run. The margin is at least 50 ms or 15% of the measured time.
  Unknown durations, short waits, full magazines, and active weapon firing
  cooldown flags skip this top-up and preserve the current cycle. A firing flag
  alone supplies no reliable remaining duration. Optional reloads wait for an
  ammo increase and a clear reload flag before resuming, even when Reload Void
  is OFF. Server variation can still make a measured estimate overrun the wait.
- **Reload Void** defaults ON and applies only while Auto Kill is enabled.
  It parks the real character using the existing void implementation before an
  Auto Kill reload request, or when the game's reload flag is observed during
  Auto Kill. Normal auto reload keeps the character visible. Switching Auto Kill
  off ends its temporary retreat. The local avatar/camera remain and the void button
  reads **RELOAD**. No automatic shots are sent while waiting. Ammo must be
  positive and the reload flag clear before returning and resuming fire.
  If void was already enabled, it stays enabled; Auto Kill then approaches its
  target again. Otherwise the temporary void is removed and normal camera
  control returns. T cancels the retreat for that magazine; F7 disables it.
  A 15-second timeout stops Auto Reload and Auto Kill, unwinds the temporary
  retreat, and requires re-enabling automation. Unequipping, death, corrections,
  reload errors, and unload also clean up. Server acceptance and protection
  from damage remain unverified; reload duration is still controlled by the game.
- **Combat Move** defaults ON, with F8 as its configurable binding. Auto Kill
  cycles between eight nearby offsets around the selected player, with a
  100 ms minimum interval between moves. It skips offsets blocked by three
  height-sampled rays and pauses if no initial position is clear. Outside void,
  movement can continue during firing cooldowns after the first shot. With void
  enabled, it instead uses the shot/retreat cycle below. Reload retreat takes
  priority. Movement does not establish invulnerability or prevent hits.
  If the first angle has an obstructed shot or cannot align the crosshair,
  recovery moves can start before the first shot. Eight unsuccessful recovery
  moves stop Auto Kill with `No clear firing angle; stopped` instead of cycling
  indefinitely. A successful firing attempt resets that recovery cycle.
- **Aimlock** enables head targeting while RMB is held. Release RMB to stop.
- **Fly (F)** toggles flight on the current avatar, including the local avatar
  while voided. WASD moves relative to the camera; Space/Left Ctrl controls
  height. There is no Shift boost. Turning fly off while voided resumes walking.
- Use the speed field or its minus/plus buttons to set 10-1000 studs/second.
  Page Up/Down adjusts the same speed by 10. The default is 50.
- Enter a target's username or unique prefix (case-insensitive), then enable
  **Auto Kill (test)**. An equipped gun is retained; otherwise a loaded backpack
  gun is equipped automatically. If only empty guns remain, one is equipped
  and reloaded.
  For example, `lv` selects `lvuqegyr4` when no other username starts with `lv`.
  An exact username wins during selection. If a prefix matches multiple players, Auto Kill
  pauses and asks for more letters. Matching uses usernames, not display names
  or physical distance. Once acquired, the player and character remain locked;
  new prefix matches do not steal the selection. Changing the target field or
  restarting Auto Kill starts a new selection. A downed/dead target, respawn, or
  departure stops the run; standing up does not restart it automatically.
- **Void (T)** moves the real character 10,000 studs sideways in X/Z and aims
  for a parking height 256 studs below its starting position. Parking stays
  above `Workspace.FallenPartsDestroyHeight` with at least 128 studs of clearance.
  While parked, it shifts 128 studs sideways and descends 64 studs once per
  second. It cycles eight positions across four depth levels, restarting the
  descent after each fourth hop. Each combat retreat also advances the cycle.
  A local-only avatar copy remains in the original area.
  An embedded animation controller plays the character's configured idle, walk,
  run, jump, fall, climb, swim, swim-idle, and seated animations on the copy.
  It reads animation IDs from the real character's `Animate` configuration;
  copied gameplay scripts stay removed. Flight uses the configured idle pose.
  Tracks load once as needed, blend when movement states change, and stop and
  clean up when void ends. `VoidAnimation` and `VoidAnimationIssue` report the
  active state and missing configuration or playback errors. Script-only
  locomotion configurations are not recreated.
  Use the normal emote wheel or `/e` commands while voided. Emote/action tracks
  played by the real character are mirrored onto the copy with matching speed,
  looping, weight, and playback position. Walking or jumping cancels the copy's
  emote and resumes locomotion. Replaying an emote starts it again. Parking hops
  leave it playing, and ending void disconnects mirroring and removes its tracks.
  `VoidEmote` reports the mirrored asset ID. Emote controls still depend on the
  game's original character controller accepting the request.
  During Auto Kill, an active emote continues on the copy if combat stops the
  original track. It keeps its playback clock, speed, weight, and loop setting
  through approaches, shots, reload retreats, and parking hops. Weapon tracks
  emitted during combat do not replace it. One-shot emotes finish normally;
  manual walking and jumping still cancel them. `VoidEmoteHeld` reports when
  the copy is continuing independently. Turning Auto Kill off restores normal
  source-following behavior.
  WASD/native movement input drives the copy's Humanoid, and Space jumps. Roblox's normal
  camera follows its Humanoid, preserving mouse-look, zoom and native shift-lock
  behavior instead of pinning the view. T returns the real character to the
  copy's current location and removes the copy. The unanchored copy uses local
  Humanoid physics and its existing collision settings, rather than a fixed
  reference plane. Walking speed, jump mode, jump height/power, and slope limit
  follow the real Humanoid. Camera shift-lock controls facing; ordinary walking
  restores automatic rotation. This is distant relocation, not
  verified server-side invisibility.
  Fly and void can remain enabled together. Entering void transfers active
  flight to the copy; leaving void transfers it back to the real character.
  F toggles flight without leaving void. Space rises and Left Ctrl descends
  while flying. The real character cycles parking positions while the copy
  moves, except during combat. Corrections stop both void and flight.
  Auto Kill can run with void enabled. The local avatar/camera remain, while
  the real character approaches the target to shoot. The button reads
  **COMBAT** during approach, **SHOT** while awaiting shot feedback, and
  **RETREAT** between firing windows when Combat Move is ON.
  The real character may be visible and vulnerable
  to other players; this is not shooting from the distant parking position.
  When Auto Kill stops or the target goes down, the real character parks again
  and the button returns to **ON**. Void starts off on every run; unload returns
  the character to the local avatar's position.
  The embedded `VoidRuntime` controller owns the temporary avatar and hover
  constraints. Failed setup rolls back; missing roots, proxies, or constraints
  stop void and release its resources. A real-character displacement over 64
  studs from the expected parking/combat position stops void and Auto Kill
  without overriding that position. An unconfirmed combat approach also stops
  both features and preserves the corrected position.
  Movement pauses while the window is unfocused or a binding is being selected.
  `shared.DersHood.GetDiagnostics().VoidIssue` reports the last runtime/setup
  failure. `VoidParkStep` and `VoidParkedPosition` report the current parking
  slot and coordinates. Parking hops pause throughout combat and the full
  100 ms shot window; frame stalls produce one hop rather than catch-up moves.
  These checks recover local state; they do not establish invisibility
  or prevent server corrections.
- **Unload**, or End, removes the UI, drawings, flight constraints, input
  listeners, and render callbacks.

With **Void + Combat Move + Auto Kill** enabled, each firing window approaches
from a clear offset, confirms the landing for 50 ms, checks line of sight and
crosshair alignment, and makes one normal Tool activation attempt. The selected
aim stays available for delayed callbacks throughout a full 100 ms shot window,
even when ammo changes or reloading starts. Reload requests wait until that
window ends. The character then parks again before the next approach, using a
different clear offset. Cooldowns and shot-confirmation backoff are spent parked.
There is at least a 50 ms retreat gap, and approaches retain their 100 ms minimum
interval. These waits and the gun's own timing limit the actual cycle rate.
An unproductive exposure window expires after 200 ms; nearby recovery moves do
not extend it. A shot activated before that deadline keeps its full 100 ms window,
so a productive exposure can last up to 300 ms before the next render update.
Ammo consumption is not proof that callbacks or server processing finished;
the fixed window does not confirm a hit or guarantee shot completion.
Eight failed recoveries stop the run. Timers are checked on render
updates, so frame stalls can extend elapsed exposure. Fly still moves the local
avatar independently. Turning Combat Move OFF restores the earlier void combat
behavior. These local checks do not guarantee invisibility, hits, or damage.

Auto Kill initially moves the character model about six studs from the target.
With Combat Move OFF it uses the original position behind the player.
It waits 50 ms to check the resulting position before firing.
Approach confirmation checks the real character against its intended landing
position, so target movement during the confirmation window does not count as
a rejected teleport. If the approach did not hold, it disables itself without firing. After the
move is applied, Auto Kill immediately camera aimlocks the selected body point under the
actual cursor, including off-center cursors. It does not move the cursor or
change the camera subject. A screen projection check pauses firing until the
chosen point is within two pixels of the cursor. Yaw-and-pitch aiming keeps the horizon
level instead of adding sideways roll when the cursor is off-center. There is
no camera interpolation or extra aim-preparation frame. Shots still wait for
the landing and screen-alignment checks. Cases
that would require flipping the view pause aiming and firing. This camera lock is automatic; it
does not require enabling the separate RMB Aimlock feature. It follows the selected part
during cooldowns and stops controlling the camera when Auto Kill stops.
The head is preferred. If it is obstructed, Auto Kill checks UpperTorso, Torso,
and LowerTorso for a clear muzzle and camera path. An exposed body part is held
for up to 200 ms while it remains clear to reduce head/body flicker; an
obstruction or removed part triggers an immediate recheck. A clear torso can be
used if the head has not streamed in yet. If all available parts are obstructed,
firing pauses and the existing movement recovery handles alternate angles.
The supplied
Ders Hood Framework source confirms two client callbacks: the main
RemoteFunction handles `Aim` and `MOUSEPOS`, and MainRemotes.InvokeServer handles
`MOUSEPOS`. While Auto Kill is active and proximity is confirmed, wrappers
provide the selected target's position/direction through these callbacks.
Original handlers still run, preserving animations and unrelated actions;
normal aiming resumes when Auto Kill stops, and unload restores the handlers.
While the character remains nearby, the selected part stays available during
weapon cooldowns, reloads, and shot feedback waits. Parking clears this aim;
callbacks then use their original handlers. Current position and character-state
checks still apply to each callback response.

Preserving existing callbacks requires the executor's `getcallbackvalue` API.
The mouse-index interception path has been removed. The script does not install
native index hooks or intercept Mouse.Hit/Mouse.Target. The status reports
`camera aimlock + callback aim` when callbacks are available. Without callback
access, it leaves the handlers untouched and uses `camera aimlock`, still
requiring the screen alignment and approach checks before firing.
Callback handlers are restored on unload. Restart Roblox to clear any mouse
hook installed by an older version; the new file does not remove an already
installed native hook. This change does not establish detection avoidance.

With crosshair alignment established across frames,
the script taps the equipped Tool at the selected repeat interval with Rapid Fire ON using Roblox's
Activate/Deactivate methods. The weapon's own cooldown still limits actual
shots; this does not establish a higher server firing rate. It follows
targets that move more than 12 studs away. Combat Move permits an approach at
most every 100 ms; with it OFF, approach attempts remain limited to once per
second. Offscreen targets can be approached. Real-character flight turns off when Auto Kill
starts so the flight constraints do not compete with teleporting. Flight on the
local void avatar remains independent of real-character combat approaches.

The weapon's own scripts still determine ammo, cooldown, range, shots and server
damage. Empty magazines stop firing and request reload through the current
Framework's verified `MainRemotes.MainRemoteEvent:FireServer("Reload", gun)`
contract. Requests retry no more than once every three seconds; the replicated
`BodyEffects.Reload` state pauses requests and shots during an active reload.
Firing resumes after ammo refills and reload finishes. The script does not
create ammunition or change ammo values. Missing ammo state or reload remotes
appear in the status label.

Combat helpers keep a loaded equipped gun, switch an empty gun to a loaded
backup when available, and select a ready loaded backup when the equipped gun
is disabled or missing its required handle. Reload and firing states keep the
current gun in place. Knocked,
dead, cuffed or attacking local characters pause Auto Kill. Knocked/dead targets
are not approached or shot. GunFiring and BlockShot states pause new shots.

Before firing, muzzle-to-target and camera-to-target rays check line of sight,
excluding the local character, camera, local void avatar, and workspace.Ignored.
A clear muzzle path alone does not establish that Mouse.Hit can see the target.
Obstructed shots pause with a status message.
After at least eight attempts and a 0.5-second observation window without an
ammo change, further attempts back off to one every 0.5 seconds. The window
allows delayed ammo updates at the faster repeat settings. An ammo change
restores the selected attempt interval. This indicates weapon activity, not
confirmed damage or kills.
These helpers are embedded in the script; no third-party modules are downloaded.
Equip, reload, approach, activation, and release errors stop further automatic
actions without breaking the render loop. The status shows the failed step;
F9 includes its error details.

Dead and ForceField-protected targets are skipped. Actual hits and kills remain
unverified. Weapons that do not respond to normal Tool activation
need separate inspection in Ders Hood.
Server acceptance of teleports, shots and damage remains unverified.

Weapon aiming and reload use the contracts verified in the supplied Ders Hood
Framework. Gun recognition uses the current MainModule's gun names, or Tools
with numeric Ammo and MaxAmmo values. No old game's entitlement attributes or
KO-state folders are used. This project has no place-ID restriction.

Settings, target username, panel position, panel visibility, and flight speed
save to `ders_hood_settings.json` in the executor's workspace when file APIs
are available. The old game's settings file is not loaded. Flight and automatic
firing always start off after loading. Aimlock requires a fresh press of its hold binding.
Rapid Fire and Auto Reload deliberately start ON even if the previous run saved
them OFF. Their bindings still persist. Rapid Fire requires a fresh held fire
input; it does not shoot by itself at startup. Automatic execution when joining
depends on the executor's auto-execute setup; these defaults apply when this
script runs.
Opening chat or the game menu, or losing window focus, stops automatic firing.
Flight stops on window focus loss, death, character removal, or a large position
jump; diagnostics appear in F9. This heuristic also detects intentional teleports
and does not identify or prevent server enforcement.

Standalone `Fly.lua` uses the same movement controls and cleanup. Its speed is
session-only, and its F/End bindings remain fixed. Selectable bindings apply to
the hub. The hub saves flight speed and keeps its UI synchronized.

Run the mocked behavior tests from the `DersHood` directory or the cloned
GitHub repository root:

```powershell
lua tests/esp_test.lua
lua tests/fly_test.lua
```

To check the exact local release artifact and print the simulated combat timing:

```powershell
lua tests/esp_test.lua release/DersHood.lua --benchmark
```

From the parent workspace, `lua DersHood/tests/esp_test.lua` and
`lua DersHood/tests/fly_test.lua` also work.

These tests validate local logic with simulated APIs. They do not confirm live
Ders Hood hits, kills, rendering, or server acceptance. S reported the standalone
flight working in the new game. The integrated features still need a live check.

The ESP benchmark simulates 20 visible avatars for 60 stationary and 60 moving
frames after warmup. Before this optimization it made 61,200 Drawing writes in
each phase. Both profiles now make zero stationary writes and 44,400 moving
writes (27% fewer), with the same 12,000 projection calls in each phase. Normal
retains 1,200 child-list scans per phase; XENO makes zero repeated scans after
warmup. These are mock API counts, not measured FPS or a live XENO benchmark.

The combat benchmark below predates the full shot-window timing fix and is retained
as a historical comparison. It uses 3,000 render frames after warmup. One Lua 5.4 CPU-time
sample took 4.406 seconds for the previous VM release and 0.197 seconds for the
new release. Both recorded 107 shot attempts, zero reposition attempts, and
3,003 camera solves. The new build is 63,950 bytes versus 345,344 bytes before.
These results describe this simulated fixture, not measured Potassium FPS.
The manifest records current build hashes and the previous release's measurement details.

`shared.DersHood.GetDiagnostics()` returns a local snapshot of target matching,
weapon/ammo state, active aim callbacks, action counters, and the current status.
`Executor`, `PerformanceMode`, and `PerformanceProfile` report runtime selection.
`Performance` includes Drawing writes, ESP updates, body scans, geometry
transforms, callback reads, camera solves, and `StatusWrites` for comparing local runs.
`ReloadRetreatActive` and `ReloadRetreatIssue` report reload retreat progress;
`VoidPhase` is `reload` while it is active.
`VoidShotPending`, `VoidExposureMs`, and `LastVoidExposureMs` report the local
shot window and elapsed exposure. `Counters.RetreatAttempts` and
`Counters.ShotFeedbackTimeouts` count retreats and missing-feedback timeouts.
`MeasuredReloadSeconds`, `ReloadTimingSamples`, `CooldownReloadActive`, and
`CooldownReloadDecision` expose cooldown top-up decisions.
`Counters.CooldownReloadRequests` counts optional reload requests.
`AimPart`, `ObservedTargetHealth`, `ObservedHealthLoss`, `ObservedAmmoConsumed`,
and `ObservedTargetDowned` distinguish aiming, attempts, ammo changes, and target
state. Health loss may come from any attacker; these observations do not prove
that this script caused damage or a kill.
It performs no actions or remote calls. See [COMPATIBILITY.md](COMPATIBILITY.md)
for the reviewed Roblox guidance and a command to print the snapshot in F9.
