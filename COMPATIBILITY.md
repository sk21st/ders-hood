# Runtime compatibility notes

This is a review of Roblox's published guidance, not a survey of installed
anti-cheat products or evidence of Ders Hood's server implementation.

Roblox recommends checking movement and physics against the game's rules.
It also recommends validating weapon positions, obstructions, timing,
ammunition, player state, and remote inputs on the server. A client-side
check can reduce invalid attempts; it cannot establish what the server accepts.

Sources:

- [Client/server validation](https://create.roblox.com/docs/scripting/security/client-server-boundary)
- [Server detection and consequences](https://create.roblox.com/docs/scripting/security/server-side-detection)
- [Movement and network ownership](https://create.roblox.com/docs/scripting/security/network-ownership)

The script already checks character states, ammo, reloads, geometry, attempt
intervals, and position after approaching a target. These are local observations,
not a guarantee against corrections or enforcement. Fly, distant relocation,
and target teleports remain subject to the server's movement rules.

The embedded RuntimeDiagnostics module records equip, approach, reload and
shot attempts separately from aim replies. It also reports the target match,
ammo, active callback bindings, and the current pause reason. A shot attempt
or ammo decrease is not proof of a hit or kill.

While the hub is loaded, print a local snapshot using:

```lua
print(game:GetService("HttpService"):JSONEncode(shared.DersHood.GetDiagnostics()))
```

Diagnostics do not send remotes, equip tools, install bindings, or upload data.
The module downloads no third-party code and uses no native hook APIs.
Executor callback access and the game's current handlers are required for
callback substitution. Camera aimlock also aligns the selected body point under the actual
cursor, including cursor offsets from the center of the viewport. Firing waits
for its screen projection to lie within two pixels of the cursor.
The camera solver keeps the horizon level, with no sideways roll; it pauses
instead of flipping the view when an upright alignment is unavailable.
Without callback access the script leaves the handlers untouched and uses this
camera path. The camera subject and cursor position remain unchanged; camera
orientation is controlled while Auto Kill has a valid, nearby target.

`LockedTarget` identifies the player held for the current run. `VoidPhase` is
`off`, `parked`, `combat`, or `reload`. During void combat the real character approaches
the target while the local avatar remains the camera subject. Other clients
may see and hit the real character. `COMBAT` does not establish invisibility.
Stopping Auto Kill parks the real character again; rejected approaches stop
both features without overriding the corrected position.

Parked void now advances once per second through eight bounded positions, and
each combat retreat advances one position. Each hop shifts 128 studs in Z;
four repeating depth levels descend in 64-stud steps. Initial depth aims for
256 studs below the original root, with the depth band raised as needed to
keep at least 128 studs above `Workspace.FallenPartsDestroyHeight`. The property
is read without changing the place's destruction settings; see the
[Workspace reference](https://create.roblox.com/docs/reference/engine/classes/Workspace#FallenPartsDestroyHeight).
Combat and pending shot windows suspend idle hops. A stalled frame performs
one hop and schedules the next for a second later. Each successful move updates
the expected root position used by correction checks. Failed movement stops
void without returning the real character over the corrected position.
`VoidParkStep` reports the slot, and `VoidParkedPosition` is a JSON-compatible
table of X/Y/Z coordinates. Proxy movement, camera follow, and the 100 ms shot
window remain independent of parked relocation.

The proxy has an embedded movement animation controller because its copied
`Animate` script is removed with other character scripts. The controller reads
existing `Animation` IDs from the real character's `Animate` configuration and
uses the proxy Humanoid's `Animator` after the proxy is parented to Workspace.
Tracks load lazily, use Idle/Movement priority, blend state transitions, and
adjust movement playback speed without restarting every frame. Jump is a
one-shot; fall, climb, swim, swim-idle, seated, and locomotion states follow the
proxy's Humanoid. Flight uses idle. No animation IDs or scripts are downloaded.
See Roblox's [animation playback guide](https://create.roblox.com/docs/animation/using).
Cleanup stops and destroys loaded tracks and temporary Animation objects while
leaving the original character's controller untouched. Missing configurations
and loading/playback failures appear in `VoidAnimationIssue`; failed loads do
not retry every frame or stop proxy movement. `VoidAnimation` reports the active
movement state. Custom script-only locomotion selection is not recreated.
Emote mirroring observes the real Animator's `AnimationPlayed` event and existing
playing tracks, filtering all configured locomotion variants and standard tool
poses by normalized animation ID. Remaining emote/action tracks play on the proxy
at Action priority. Looped playback, speed, target weight, and playback position
follow the source; position sync waits for the proxy track's asset length to load.
Walking and jumping cancel the proxy emote until the source is explicitly replayed.
Starting another emote replaces it. The original tracks remain under the game's
control. Cleanup disconnects the observer and destroys only proxy resources.
`VoidEmote` reports the current mirrored animation ID. Original emote controls
must produce a playing track on the real character for it to be mirrored.
While Auto Kill runs, an active proxy emote may continue independently after
the real character's track stops or fades out. Its playback position is not
resynchronized to the stopped source. Combat and reload-retreat animation
events with a different asset ID are ignored while this emote is active.
Explicit replay of the current emote resets source following. Parking changes
do not stop or restart the track. Existing loop flags remain in effect, so
one-shot emotes finish naturally. Manual proxy movement and jump/air states
still cancel playback. Turning Auto Kill off resumes the normal source rules.
`VoidEmoteHeld` reports independent playback. Tests cover three consecutive
shot/retreat cycles, reload animation before its replicated flag, reload parking,
manual cancellation, natural completion, and Auto Kill being disabled.
Mock tests cover movement states, emotes, flight, parking, errors, and cleanup;
live rig rendering and asset permissions still need an in-game check.

Void walking now delegates movement and jumping to the unanchored local
Humanoid, preserving copied body collisions and native gravity instead of
moving an anchored copy across an artificial floor. Movement settings follow
the real Humanoid, including both jump modes. See Roblox's
[Humanoid reference](https://create.roblox.com/docs/reference/engine/classes/Humanoid).
Flight targets this local avatar while voided, leaving the real character's
hover separate. Entering/leaving void transfers active flight between avatars;
turning flight off resumes Humanoid movement. Corrections stop flight before
cleanup, preserving the real character's corrected position. These paths have
mocked regression coverage; live collision, animation, camera, and server
behavior still need an in-game check.

Aim callbacks retain the selected body part between render frames, including weapon
cooldown frames. `Counters.AimReplies` and `Counters.PositionReplies` count
responses that actually used that target. If shot attempts increase while both
reply counts remain unchanged, the current weapon has not used these verified
callback paths. `CrosshairAligned` reports the separate local screen-alignment
check; neither it nor the reply counters establish server hits or damage.

The configured attempt interval defaults to 20 ms and accepts 20–200 ms. The weapon's own
cooldown and replicated firing/reload states still control accepted shots.
The scheduler sends at most one attempt per render frame and does not replay
missed shots after a stall. At least eight attempts and a 500 ms observation
window without an ammo change trigger the existing 500 ms backoff.

Rapid Fire and Auto Reload start enabled when the hub runs. Rapid Fire repeats
manual held left-click input; it does not patch Tool.Enabled, change cooldown
fields, modify ammunition, or alter the server's reload completion. Manual
reloads and Auto Kill share the same per-gun request throttle. Turning Auto
Reload off prevents both paths from requesting a reload. Manual fire is paused
while void is parked; Auto Kill continues to own the void combat phase.
Diagnostics include `RapidFire`, `AutoReload`, `WeaponStatus`,
`Counters.ManualShotAttempts`, and `Counters.ManualReloadRequests`.

Reload Void applies only while Auto Kill is enabled. It creates a temporary
retreat before an Auto Kill reload request, or responds to the existing reload
flag during Auto Kill. Normal auto reload stays visible. Disabling Auto Kill
ends its temporary retreat. It waits for ammo and reload completion, with a
15-second timeout. It reuses user-enabled void instead of removing it afterward.
Manual cancellation is remembered until the magazine refills. This relocation
does not establish invulnerability and does not shorten server reload timing.
`ReloadRetreatActive` and `ReloadRetreatIssue` report its lifecycle locally.

Combat Move cycles through nearby offsets at a minimum 100 ms interval and
samples three heights for obstructed paths before selecting a position. These
ray checks do not establish full-body clearance, a valid floor, or server
acceptance. Aiming updates immediately after relocation, but firing waits for
the 50 ms landing check and two-pixel crosshair check. A rejected landing stops
automation instead of repeatedly overriding the server's position correction.
Diagnostics include `CombatMove`, `CombatMoveIssue`, `CombatPositionIndex`, and
`Counters.RepositionAttempts`. No unhittable state has been established.

With Void and Combat Move both enabled, Auto Kill makes one Tool activation
attempt per firing window, then holds the full 100 ms shot window before retreat.
Ammo changes, an empty magazine, and reload flags do not shorten that window;
automatic reload requests wait until it ends. Aim callbacks remain current during
the wait and revert to their original behavior while parked. A 200 ms exposure
deadline spans nearby recovery moves. A shot started before that deadline keeps
its full window, allowing up to 300 ms of productive exposure. Deadlines are
checked on the next render update, rather than guaranteed
in real time during a frame stall. Retreat gaps last at least 50 ms, approaches
retain the 100 ms minimum interval, and weapon cooldowns and confirmation
backoff are spent distant from the target. Reload retreat reuses the same avatar.
These timings are local scheduling bounds, not guarantees about replication,
visibility, server hits, damage, or immunity. Mock tests cover sequencing,
timeouts, delayed aim, backoff, corrections, reload, cleanup, and concurrent
proxy flight. No live server test was available.
Diagnostics expose `VoidShotPending`, `VoidExposureMs`, `LastVoidExposureMs`,
`Counters.RetreatAttempts`, and `Counters.ShotFeedbackTimeouts`.

Cooldown top-ups use completed reload requests observed on the same Tool
instance. They require a partially filled magazine and enough remaining time
before the known next firing/approach/probe deadline for the slowest observed
reload plus max(50 ms, 15%). A boolean weapon cooldown supplies no duration;
unknown timings and insufficient windows skip the optional request. Active
top-ups wait for an ammo increase with Reload clear, rather than treating the
existing partial ammo as completion. This wait also applies with Reload Void
OFF. A 15-second timeout stops automation and discards that timing sample.
Measured timing is an estimate; server latency or changed weapon behavior can
extend an actual reload beyond the planned window. Tests use mocked timing;
no live timing or hit-rate measurement is claimed.

Blocked or unaligned first-shot positions can trigger recovery movement even
before the first firing attempt. Eight failed recovery moves stop the run.
`RecoveringAim`, `RecoveryAttempts`, and `FireIntervalMs` report this state and
the configured timing. These are local observations, not proof of damage or an
increased server firing rate.

Head-first aim selection can fall back to clear UpperTorso, Torso, or LowerTorso
parts. A visible body choice is held for at most 200 ms before checking for a
clear head again; obstruction and removal invalidate it immediately. Both
callback and camera aiming use the same selected part.
`AimPart`, `ObservedTargetHealth`, `ObservedHealthLoss`, `ObservedAmmoConsumed`,
and `ObservedTargetDowned` report local observations. Health loss has no attacker
attribution; ammo decreases do not establish hits. No confirmed kills are inferred
from trigger requests alone.
