# Delta t

**Delta t** is a co-op puzzle game for two iPhones, drawn in a flat cartoon sci-fi style. The **Astronaut** walks the deck of the starship CELESTIAL and has to disarm a singularity charge that is sealed by five console locks. **Mission Control** has the only manual. The distance between the two phones sets how fast the ship's clock runs. Huddled together, the manual is clear but the clock races. At medium range it runs true. Far apart, the clock slows (time dilation) and buys the Astronaut time, but words in the manual glitch into scrambled noise and back.

## Install

| Need | Notes |
|---|---|
| **Metal Toolchain** | Compiles the manual's paper shader (`Shared/Manga.metal`). Recent Xcode ships it separately: run `xcodebuild -downloadComponent MetalToolchain` once. |
| **Xcode 16 or later** (Mac App Store) | The project uses Xcode 16 folder-synced groups. Older Xcode can't open it. |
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

- The Astronaut phone plays in **landscape**. The clock, strikes and locks are on the left rail, and the range panel and USE button are on the right, so the deck map gets the full height.
- Drag the **joystick** (bottom left) to move. Speed follows how far you push it. A hardware keyboard or the simulator also accepts WASD and the arrow keys. **E** or **Space** does USE.
- Mission Control stays in **portrait** for reading the manual.
- Walk up to a glowing console and tap **USE**. The CORE room holds the charge's status board.
- Tap the range panel to open its settings. With **UWB SENSOR** on, the phones measure their real distance. Turn it off to drag a distance slider instead. Either phone can flip it, and both phones stay in sync.

## The five locks

The rulebook is generated from a seed for every mission, so players can't memorise the answers.

| Room | Astronaut sees | Manual holds |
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

| Distance | Band (meter colour) | Ship clock | Manual |
|---|---|---|---|
| < 0.6 m | very close (red) | ×3.0, races | Fully readable |
| 0.6–1.5 m | close (amber) | ×1.25, a little fast | Fully readable |
| 1.5–5 m | medium (green) | ×1.0 | Some words scramble for 1–2 s |
| 5–8 m | far (violet) | ×1.0 → ×0.5 at 8 m | Up to 55 % of words scrambled |

The range panel shows only the distance in metres and a 0–8 m segmented meter; the number takes the colour of the band it is in. Ship speed (star streaks, drive hum) follows β = 0.943·√level.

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
  Astronaut/Ship.swift     deck layout, movement/collision, timer, strikes
  Astronaut/ShipView.swift landscape deck: hull, rooms, props, consoles; side-rail HUD, joystick
  Astronaut/Puzzles.swift  the five console puzzles
  Control/Manual.swift     manual pages as glitchable tokens + GlitchField
  Control/ControlView.swift holographic dashboard, 3D-tilted manual, search
  Shared/UI.swift          palette, chunky panels/buttons, range panel, end screen
  Shared/Art.swift         cartoon drawings: crew mascot, ship badge, space backdrop
  Shared/Manga.metal       screentone shader for the manual paper
  Shared/Sound.swift       synthesised sound effects and drive hum
  Shared/Tilt.swift        device tilt for the manual's parallax
  Shared/Orientation.swift landscape lock for the Astronaut, portrait for everything else
```

The two roles are kept separate: the Astronaut's phone never builds a `Manual`, and Mission Control's phone never builds a `Bomb`. Only the seed and the telemetry (clock, strikes, which locks are sealed) cross the link.

## Art direction

Everything uses flat cartoon sci-fi:

- Saturated toy colours with thick ink outlines.
- Hard, unblurred drop shadows.
- Chunky rounded type, with no neon glows.

The deck is a top-down ship with a 3/4 view:

- Every room has its own floor pattern and a back wall.
- Props include pilot chairs, a satellite dish, a shield dome, breaker cabinets, crates and coolant tanks.
- Doorways carry hazard strips.
- The engines flare as the ship speeds up.

The crew mascot is an original bubble-helmet astronaut. Mission Control reads a paper manual on a clipboard under a desk lamp; the lamp's falloff toward the page edges is printed as manga screentone (`Shared/Manga.metal`), and glitched words break into pink and cyan noise.

The palette and components live in `Shared/UI.swift`; the drawings live in `Shared/Art.swift` and `Astronaut/ShipView.swift` (`DeckArt`).

## Sound

Sound is synthesised at launch with AVAudioEngine (`Shared/Sound.swift`), so there are no audio files:
- Key clicks, console prompts, console open/close, page flips.
- A buzzer on strikes, a chime per sealed lock, a win fanfare or a low boom at the end.
- A double beep every two seconds in the last minute.
- The galaxy-warp drive hum on the Astronaut's phone, climbing in pitch as the ship speeds up.
- It respects the silent switch, and the lobby has a mute key.

## Art credits

- All drawings are made in code for this project. No Among Us art or other game assets are used.
- Third-party art is CC0 (public domain) from [Kenney](https://kenney.nl). Credit isn't required, but it's given here:
  - **Planets**: `planet-0` … `planet-7`, one per destination in `Rulebook.planets`.
  - **Kenney Future** font (from UI Pack: Sci-Fi) for titles and buttons (`Celestial/Fonts`).
