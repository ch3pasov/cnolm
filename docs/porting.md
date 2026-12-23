[CNOLM](../.github/README.md) &nbsp; / &nbsp; Making the port &nbsp; · &nbsp; [Play on Roblox](https://www.roblox.com/games/94537388263215/CRAP-No-One-Loves-Me)

# A phone, a coffin and one very stubborn letter

[![The first station hangs over a pale landscape, with a chain floating in the pink sky](images/the-station.jpg)](images/the-station.jpg)

*The first station in Roblox. The rail you walk up to and the road you ride away on share a sky.*

We kept a copy of the [Windows game](https://archive.org/details/CNOLMWin) running under Wine alongside Roblox Studio. Sometimes the most revealing test was to put the controller down. With the camera still, we could see exactly what was moving in the picture. A few white dashes in the opening credits turned out to be as useful as a whole run down the track.

## Starting with a swipe

[![The character picker in the bar, with the hand wrapped around the phone](images/the-bar.jpg)](images/the-bar.jpg)

The first broken thing you could feel was the phone. Hold still and the thumb sat on the glass. Swipe quickly between people and the case seemed to slip out of the hand.

The portrait has to sit between the palm and the fingers. To make room, we moved parts of the hand to different depths, scaling them around the camera so they still lined up on screen. The case had just one joint, yet it was going through the same animation machinery as the fingers. On a moving camera that could put it one frame behind the glass.

Now [the case follows the glass](../src/Race/HandsetMotion.luau) as a rigid piece. The fingers still bend. [The portrait](../src/Race/ProfilePhone.luau) changes during the swipe, when the camera can actually hide the cut. The useful test here was to reverse direction halfway through a swipe.

## Walking onto a race course

In an early build, leaving the station felt like loading another level. You could see it in the sky. The platform had one color and the road had another.

[The station](../src/Race/Station.luau) now places the walking character, the boarding trigger and the cameras together at the start of the course. The character can keep walking in the room's own coordinates. The same transformation puts everything where it belongs on the road.

[![An airborne coffin above a purple track, with two trails and the distant figure visible](images/the-jump.jpg)](images/the-jump.jpg)

The revealing driving test was a hard left followed immediately by a hard right. Predicting the next pose from the newest key press could make the coffin jump backwards. We keep [the simulation](../src/Race/Simulation.luau) at 60 steps a second and [draw between two completed poses](../src/Race/RenderPose.luau). A smoother camera can no longer change which coins you touch.

You can repeat a smaller version of this test on the [practice track](../.github/README.md#build-the-practice-track). For the full campaign we also drive each course twice, once from the starting line and once through the station. Those runs check that the game can finish. We still need to watch for things like a camera slipping behind a wall on a steep turn.

## Finding the missing lines

The opening logos looked suspiciously clean. We sampled **635 frames** from the Windows game across the opening cards, menu, bar, nine stations and ending. The short white streaks had a rhythm. Waiting for one to pass was a much better comparison than picking two pretty frames.

| Windows under Wine | Roblox Studio |
| :---: | :---: |
| [![Arcane Kids on Windows with white dashes above the letters](images/wine.png)](images/wine.png) | [![The same Arcane Kids camera angle in Roblox with the tracking effect enabled](images/roblox.png)](images/roblox.png) |

*Open either image at full size. Look above the letters, then follow the lines down the floor.*

For **this pair of frames** we measured the six visible bands from the top, scaling both pictures to a height of 640 pixels.

| Band | 1 | 2 | 3 | 4 | 5 | 6 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Windows | 42 | 162 | 203 | 324 | 486 | 606 |
| Roblox | 40 | 160 | 205 | 325 | 487 | 607 |
| Difference in pixels | 2 | 2 | 2 | 1 | 1 | 1 |

[VideoSignal](../src/Race/VideoSignal.luau) follows two grids, usually 400 rows for the picture and 240 for the interference. It calculates which rows repeat and when the noise passes over them. [SignalField](../src/Race/SignalField.luau) shares a small noise texture across the screen. [FilmOutput](../src/Race/FilmOutput.luau) combines the views so the effect continues across a split screen.

Matching the height of a dropout is one useful measurement. Look at the faces of the gold letters and you'll still see differences in light, shadow and edge softness between the two renderers.

## The Vape Beyond → The Tape Beyond

There was one deliberate change in the opening room. The original neon sign read **The Vape Beyond**. We ran into a warning while filling out the [Roblox content questionnaire](https://create.roblox.com/docs/production/promotion/content-ratings#controlled-substance). Even the [age-restricted rules](https://en.help.roblox.com/hc/en-us/articles/15869919570708-Age-Restricted-Content-on-Roblox) exclude vaping paraphernalia. We wanted to keep the joke, the lettering and the room. Changing one letter gave us a shop that could sell the tape the whole game seems to be playing on.

| Original | First attempt | Shipped in Roblox |
| :---: | :---: | :---: |
| [![The Vape Beyond in the original handwriting](images/vape.png)](images/vape.png) | [![The clipped T reads like an F](images/first-letter.png)](images/first-letter.png) | [![The Tape Beyond with a continuous neon T](images/tape.png)](images/tape.png) |

There was already a perfectly good capital T in **The**. We borrowed it. Unfortunately it shared a loop with the **h**. Once we separated the two, the sign read **The Fape Beyond**.

The second T is drawn from scratch. [Three Bézier curves](../delivery/TapeSign.luau) trace the top stroke, the descent and the little curl at the bottom. Each pixel gets a bright core and a soft glow according to its distance from the stroke. At the right edge, the glow blends into the original **a**.

[![The final neon sign above the lounge in Roblox, seen from across the room](images/lounge.jpg)](images/lounge.jpg)

*The Tape Beyond in the live room, Roblox version 19.*

The [server](../delivery/Load.server.luau) checks the original sign's fingerprint, unpacks a copy, draws the T and sends the finished room to the player. We compared both 512 × 256 images. Only **3,256 pixels** changed, all around that letter. The alpha channel stayed identical. The local archival build still says **Vape**.

We even have [a test for the letter](../ci/model_test.luau). It checks both ends of the top stroke, the curl, the absence of the extra bar and what happens if we draw the same T twice.

<details>
<summary>One last frame from the ending · spoiler</summary>

[![A pink skeleton in free fall against a green sky, crossed by a band of interference](images/flight.jpg)](images/flight.jpg)

</details>

---

[Play CRAP! No One Loves Me](https://www.roblox.com/games/94537388263215/CRAP-No-One-Loves-Me) &nbsp; · &nbsp; [Builds and releases](releasing.md) &nbsp; · &nbsp; [Original game credits](https://www.torahhorse.com/index.php/work/crap-no-one-loves-me/)
