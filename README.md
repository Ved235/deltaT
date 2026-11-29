# CELESTIAL: Out of Sync

CELESTIAL is a co-op puzzle game for two iPhones, drawn in a realistic anime / manga sci-fi style. The **Astronaut** sits in a 3D cockpit and has to disarm a singularity charge that is sealed by five console locks. **Mission Control** has the only manual. The distance between the two phones sets the ship's speed. Far apart, the ship's clock runs slower (time dilation), so the Astronaut gets more time, but words in the manual glitch into scrambled noise and back. Close together, the manual is clear and the clock runs at full speed.

## Install

| Need | Notes |
|---|---|
| **Xcode 16 or later** (Mac App Store) | The project uses Xcode 16 folder-synced groups. Older Xcode can't open it. |
| **Metal Toolchain** | Compiles the manga shaders (`Shared/Manga.metal`). Recent Xcode ships it separately: run `xcodebuild -downloadComponent MetalToolchain` once, or accept Xcode's prompt. |
| 2× iPhone on **iOS 17+** | iPhone 11 or later for Ultra-Wideband ranging. The simulator works for testing. |
| Apple ID | A free account is enough to sideload onto your own phones |

There are **no third-party packages**. Everything uses Apple frameworks: SwiftUI, Observation, MultipeerConnectivity, NearbyInteraction and CoreMotion.

## Run

1. Open `Celestial.xcodeproj` in Xcode.
2. Select the target, then **Signing & Capabilities**. Pick your Team. If Xcode says the ID is taken, change the Bundle Identifier (`com.camhacks.celestial`) to something unique.
3. Plug in iPhone #1 and press **Run**. Do the same for iPhone #2.
4. On each iPhone, open Settings → General → VPN & Device Management and trust your developer certificate. When the app asks for **Local Network** and **Nearby Interactions** access, allow both.
5. Phone A: choose a role, tap **CREATE ROOM**, and read out the 4-letter code. Phone B: type the code and tap **JOIN**. Phone B takes the other role automatically.

The phones connect directly to each other (peer-to-peer Wi-Fi or Bluetooth) with MultipeerConnectivity. No server or internet connection is needed. Wi-Fi and Bluetooth must be on.

## Controls (Astronaut)

- The Astronaut phone plays in **landscape**, in the pilot's seat. The glowing charge clock and strikes sit top left, the range panel top right.
- **Drag** anywhere to look around the cockpit. The view turns in a clamped arc (about 40° left and right, a little up and down) and glides to a stop when you flick.
- **Tap** a console to open its puzzle in a modal window. Unsealed consoles show a blinking red warning triangle, and red chevrons at the screen edges point to unsealed consoles that are out of view.
- A hardware keyboard or the simulator also accepts the arrow keys to look, **1**–**6** to open consoles, and **Esc** to close one.
- The centre screen and the intercom (far right) show the charge clock. The glare-shield annunciator lists every lock.
- Mission Control stays in **portrait** for reading the manual.
- Tap the range panel to open its settings. With **UWB SENSOR** on, the phones measure their real distance. Turn it off to drag a distance slider instead. Either phone can flip it, and both phones stay in sync.

## The five locks

The rulebook is generated from a seed for every mission, so players can't memorise the answers.

| Console | Astronaut sees | Manual holds |
|---|---|---|
| COMMS | A numbered morse transmission with a blinking lamp, plus a text field | A *scrambled* "stellar" morse alphabet. Earth morse is wrong. |
| ELECTRICAL | 3 left and 3 right wires, each with a colour and an A/B/C tag; you drag to connect them | A 6×3 table: (left colour, tag) → right socket colour |
| REACTOR | 6 glyph buttons | A master order of 16 glyphs. Seals must be pressed in that order. |
| SHIELDS | 3 coloured lights (I–III) and 7 unnumbered hex cells | A numbered hex diagram and a light×colour table. Cells listed an odd number of times get primed (XOR). |
| NAVIGATION | A constellation among noise stars, maybe rotated, and 4 planet buttons | An atlas of 8 constellations → destination planet |

- Each wrong input is a strike. All consoles share one strike pool, and 3 strikes means you lose.
- You also lose if the ship clock reaches zero.
- You win when all five locks are sealed.

## Distance → gameplay

All tuning values are in `Celestial/Core/Model.swift`, in the `Tuning` enum:

| Distance | Tier | Astronaut (γ) | Manual |
|---|---|---|---|
| < 1.5 m | CLOSE | γ = 1, clock at full speed | Fully readable |
| 1.5–5 m | MEDIUM | γ ≈ 1.1–1.8 | Some words scramble for 1–2 s |
| 5–8 m | FAR | Up to γ ≈ 3 (clock ×0.33) | Up to 55 % of words scrambled |

Ship speed follows β = 0.943·√level, and the clock slows by γ = 1/√(1−β²).

## Distance sensing: Ultra-Wideband

The phones measure their distance with Ultra-Wideband through Apple's NearbyInteraction. This code is ported from the team's `UWBProximity` prototype and lives in `Celestial/Core/Ranging.swift`.

- When a mission starts, each phone opens an `NISession` and sends its discovery token over the game's existing MultipeerConnectivity link. Both phones then range each other. No second Bluetooth pairing is needed.
- Each phone smooths its own readings and applies them locally.
- Readings are clamped to the game's 0–8 m range.
- The screen stays awake during a mission, because iOS pauses UWB when the phone locks.

**Debug switch.** At the top of `Ranging.swift`, set `RangingConfig.useUWB = false` to skip UWB entirely. The game then uses the distance slider (the old placeholder), which is handy for testing puzzles at a desk.

**Automatic fallback.** These cases fall back to the slider:

- Phones without a UWB chip.
- Any device where the user denies Nearby Interactions.

**Simulator.** Two simulators running the app also range each other. Xcode simulates the distance from the simulator windows.

## Code map

```
Celestial/
  App.swift                lobby + routing (each phone shows only its own interface)
  Core/Model.swift         roles, messages, Tuning, seeded RNG
  Core/Rulebook.swift      seeded manual rules + the astronaut's concrete bomb
  Core/PeerLink.swift      MultipeerConnectivity room-code link
  Core/Mission.swift       session coordinator, 60 Hz clock, ranging hookup
  Core/Ranging.swift       UWB ranging (NearbyInteraction) + RangingConfig.useUWB debug switch
  Astronaut/Ship.swift     timer, strikes, sealed locks, distance flown
  Astronaut/Cockpit.swift  3D cockpit: camera, perspective-mapped panels, drag-to-look, starfield
  Astronaut/CockpitPanels.swift console faces with live previews, warning signs, intercom
  Astronaut/ShipView.swift landscape screen: cockpit, HUD, puzzle modal
  Astronaut/Puzzles.swift  the five console puzzles
  Control/Manual.swift     manual pages as glitchable tokens + GlitchField
  Control/ControlView.swift dark control room, intercom clock, lamp-lit manual, search
  Shared/UI.swift          palette, panels/keys, glowing clocks, warning signs, range panel, end screen
  Shared/Art.swift         drawings: helmet badge, ship badge, space backdrop
  Shared/Manga.metal       screentone / hatching / speed-line shaders
  Shared/Sound.swift       synthesised sound effects and ambience
  Shared/Tilt.swift        device tilt for the manual's parallax
  Shared/Orientation.swift landscape lock for the Astronaut, portrait for everything else
```

The two roles are kept separate: the Astronaut's phone never builds a `Manual`, and Mission Control's phone never builds a `Bomb`. Only the seed and the telemetry (clock, strikes, which locks are sealed) cross the link.

## Art direction

Realistic anime / manga sci-fi, drawn entirely in code:

- Thin near-black linework (1 pt) on everything.
- Cel shading: a soft gradient plus one hard-edged shadow band, with a thin rim highlight on lit edges.
- Low-key lighting. The cockpit and the Mission Control room are dark; light comes from screens, lamps and the stars.
- Clocks glow. The charge clock, the cockpit intercom and the Mission Control intercom use bright digits with bloom over faint "88:88" ghost segments.

**Cockpit.** The flight deck is a ring of five window bays around the pilot's eye: roof, glass, glare shield, slanted instrument face and lower body. Each surface is an ordinary SwiftUI view mapped onto its 3D quad with an exact perspective transform (a square-to-quad homography in `projectionEffect`), so the panels stay sharp and correctly foreshortened as you look around.
- The stars outside are real 3D points. They stream past at a speed set by β and stretch into motion-blur streaks. As the ship nears light speed they red-shift from white through amber to deep red, and a red glow builds ahead.
- Consoles show live previews (radar sweep, comms waveform, wiring, reactor glyphs, shield hexes, the charge clock) with a blinking red warning triangle until sealed.

**Manga print shaders** (`Shared/Manga.metal`, GPU, applied with SwiftUI `colorEffect`). These are rebuilt from the screentone, hatching and cross-hatching materials in the team's *Manga shaders* Blender set:
- Shading is re-printed like a manga page: flat light tone where lit, a 45° screentone dot screen in mid-shadow, diagonal hatching below that, and cross-hatching in the deepest shadow.
- On the cockpit it runs inside each perspective-mapped surface, so the dots and hatch lines foreshorten with the 3D panels. It is also applied to UI panels, keys, planets, the control room and the lamp falloff on the manual's paper edges.
- `speedLines` draws manga focus lines rushing in through the windows as the ship nears c.

**Sound** (`Shared/Sound.swift`) is synthesised at launch with AVAudioEngine, so there are no audio files:
- Key clicks, console taps, modal open/close, page flips.
- A buzzer on strikes, a chime per sealed lock, a win fanfare or a low boom at the end.
- A double beep every two seconds in the last minute.
- A drive hum on the Astronaut's phone that climbs in pitch with β, and static crackle at Mission Control as the manual decays.
- It respects the silent switch, and the lobby has a mute key.

**Mission Control** sits in a dark room under one warm desk lamp. The manual is a paper page on a steel clipboard, printed in a serif face, and glitched words break into pink and cyan noise.

The palette and components live in `Shared/UI.swift`. The drawings live in `Shared/Art.swift`, `Astronaut/Cockpit.swift` and `Astronaut/CockpitPanels.swift`.

## Art credits

- All drawings are made in code for this project. No Among Us art or other game assets are used.
- Third-party art is CC0 (public domain) from [Kenney](https://kenney.nl). Credit isn't required, but it's given here:
  - **Planets**: `planet-0` … `planet-7`, one per destination in `Rulebook.planets`.
