<a href="https://www.roblox.com/games/94537388263215/CRAP-No-One-Loves-Me"><img src="../docs/images/title.jpg" width="100%" alt="CRAP! No One Loves Me — open the game on Roblox"></a>

<p align="center">
  <strong><a href="https://www.roblox.com/games/94537388263215/CRAP-No-One-Loves-Me">Play on Roblox</a></strong>
  &nbsp; · &nbsp; <a href="../docs/porting.md">Making the port</a>
  &nbsp; · &nbsp; <a href="#build-the-practice-track">Build the practice track</a>
  &nbsp; · &nbsp; <a href="../docs/releasing.md">Builds and releases</a>
</p>

# CRAP! No One Loves Me

An unofficial Roblox port of [Arcane Kids’ 2015 game](https://www.torahhorse.com/index.php/work/crap-no-one-loves-me/), written in Luau.

Pick a stranger on a phone in a purple bar. Climb through the window. A little way down the line, a sign welcomes you to **THE END OF YOUR LIFE**. This is the tutorial.

<p align="center">
  <a href="../docs/images/the-bar.jpg"><img src="../docs/images/the-bar.jpg" width="49%" alt="Choosing a character on a phone in the purple lounge"></a>
  <a href="../docs/images/the-station.jpg"><img src="../docs/images/the-station.jpg" width="49%" alt="The turquoise station under a pink sky, with a coffin in each gate"></a>
</p>

From there you ride a coffin through [eight courses](../src/Race/Courses.luau). Play solo or share a screen with a second player on the same device. Each Roblox server takes one account.

[![A coffin clears a purple bend high above the road, with a giant watching from the skyline](../docs/images/the-jump.jpg)](../docs/images/the-jump.jpg)

## How to fly a coffin

| Action | Keyboard | Second keyboard layout | Gamepad |
| --- | --- | --- | --- |
| Steer | W A S D | Arrow keys | Left stick |
| Join, select or jump | C | . | A |
| Dive | V | / | X |

For thrust, release jump after takeoff, then press and hold it again. On touchscreens, use the stick and the two on-screen buttons.

## One letter in the bar

| Windows | Roblox |
| :---: | :---: |
| ![The original neon sign reads The Vape Beyond](../docs/images/vape.png) | ![The Roblox sign reads The Tape Beyond](../docs/images/tape.png) |

We changed **The Vape Beyond** to **The Tape Beyond**. It took one letter to turn the shop sign into a VHS joke. It took two attempts to make that letter look like a T.

[See the failed first attempt, compare the opening credits, and find out why the phone came apart →](../docs/porting.md)

## Build the practice track

You can drive a small procedural track directly from this repository. It uses the game's steering, jumps and collision code. You only need Git, Python 3.9+, [Rojo 7.8.1 and Lune 0.10.5](../rokit.toml) on your path, plus Roblox Studio to play.

```sh
git clone https://github.com/ch3pasov/cnolm.git
cd cnolm
python3 ci/build.py --practice
```

Open `build/Practice/CNOLM-Practice.rbxl` in Studio and press **F5**. Press **R** or gamepad **Y** to restart the run. No API key or campaign files are needed.

For the bar, music, story and all nine starts, [play the full game on Roblox](https://www.roblox.com/games/94537388263215/CRAP-No-One-Loves-Me). The campaign uses separate Roblox assets. The [build guide](../docs/releasing.md) covers local builds with compatible material, tests and how a change reaches the live game.

## Credits

Arcane Kids made the original game for Fantastic Arcade. [Ben Esposito’s project page](https://www.torahhorse.com/index.php/work/crap-no-one-loves-me/) tells its story. The [Roblox port](https://github.com/ch3pasov/cnolm) is an independent preservation project by [ch3pasov](https://github.com/ch3pasov).

The original artwork, music and recordings belong to their respective creators. This repository includes selected stills for documentation. It does not distribute the campaign asset packs or grant permission to reuse the original materials.
