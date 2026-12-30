<a href="https://www.roblox.com/games/94537388263215/CRAP-No-One-Loves-Me"><img src="../docs/images/title.jpg" width="100%" alt="CRAP! No One Loves Me — open the game on Roblox"></a>

<p align="center">
  <strong><a href="https://www.roblox.com/games/94537388263215/CRAP-No-One-Loves-Me">Play on Roblox</a></strong>
  · <a href="../docs/porting.md">Making of</a>
  · <a href="#build-the-practice-track">Build</a>
</p>

# CRAP! No One Loves Me

An unofficial Roblox port of [Arcane Kids’ 2015 game](https://www.torahhorse.com/index.php/work/crap-no-one-loves-me/), written in Luau.

Pick a stranger on a phone in a purple bar. Dive through the window. A little way down the line, a sign welcomes you to **THE END OF YOUR LIFE**. This is the tutorial.

<p align="center">
  <a href="../docs/images/the-bar.jpg"><img src="../docs/images/the-bar.jpg" width="49%" alt="Choosing a character on a phone in the purple lounge"></a>
  <a href="../docs/images/the-station.jpg"><img src="../docs/images/the-station.jpg" width="49%" alt="The turquoise station under a pink sky, with a coffin in each gate"></a>
</p>

From there you ride a coffin through [eight courses](../src/Race/Courses.luau). **Play** starts a local run. On desktop, a second player can join on the same device.

**Already playing solo?** Press **M** or gamepad **B** to pause. On a phone, tap the menu button twice. Choose **Online Co-op**, then **Quick Match** or **Invite a Friend**. A friend who's already playing can choose **Join Friend**. You can cancel and resume your run until you join a match. Online play requires a two-seat server with **Vanilla Game** off.

Each player controls the rider marked **YOU**. Both can see the two halves of the track. Board when you're ready. If your partner takes off first, press jump to get up and walk to the free coffin. Either player can pause or retry after a loss. The winner advances the pair to the next course. [Setup and testing](../docs/releasing.md#online-co-op)

[![A coffin clears a purple bend high above the road, with a giant watching from the skyline](../docs/images/the-jump.jpg)](../docs/images/the-jump.jpg)

## How to fly a coffin

| Steer | Jump | Dive |
| --- | :---: | :---: |
| WASD | <kbd>C</kbd> | <kbd>V</kbd> |
| Arrow keys | <kbd>.</kbd> | <kbd>/</kbd> |
| Left stick | <kbd>A</kbd> | <kbd>X</kbd> |

Pick one row per player. Press jump to join and select a character. For thrust, release jump after takeoff, then press and hold it again. On touchscreens, use the stick and the two on-screen buttons.

**Play as yourself.** Your Roblox outfit joins the three regulars at the bar once it loads. On a phone, press **A** to join, move the stick right from the first portrait to see your avatar, then press **A** to choose. Turn on **Options → Vanilla Game** for the original three. The switch starts off. You can change the cast until someone picks a character. After that, changes apply on your next visit to the bar.

**Take a break.** Tap the menu icon twice, then choose **Resume** to pick up where you left off in the same session. Starting a new game asks for confirmation. If you get stuck, use **Respawn** in the Roblox menu to restart the current section.

**Between runs.** Let the first second of the phone or death animation play, then tap anywhere to continue. The end film also takes two taps on its skip icon, so a stray tap won't skip the ending.

## One letter in the bar

| Windows | Roblox |
| :---: | :---: |
| ![The original neon sign reads The Vape Beyond](../docs/images/vape.png) | ![The Roblox sign reads The Tape Beyond](../docs/images/tape.png) |

We changed **The Vape Beyond** to **The Tape Beyond**. It took one letter to turn the shop sign into a VHS joke. It took two attempts to make that letter look like a T.

[See the first attempt](../docs/porting.md#the-vape-beyond--the-tape-beyond) · [Compare the VHS effect](../docs/porting.md#finding-the-missing-lines) · [Fixing the phone](../docs/porting.md#starting-with-a-swipe)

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
