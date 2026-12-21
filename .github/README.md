# CNOLM

Private Roblox project for the Luau port. The [Roblox experience](https://create.roblox.com/dashboard/creations/experiences/10792381597/overview) is private. The full preservation build stays local.

## Source and content

The code here shares the local client's simulation, controls, rendering and scene logic. Original level exports, recordings, geometry, textures, music, archives and compiled places are excluded. The [Windows archive](https://archive.org/details/CNOLMWin) is a reference. Its availability does not establish redistribution rights.

Install the versions pinned in `rokit.toml` and run the input and projection checks with `lune run tests/controls`, `lune run tests/mobile`, `lune run tests/frustum` and `lune run tests/grip_rows`. Only add reviewed source files to the allowlist in `.gitignore`.
