# Scripts

`extract-system-icons.sh` extracts Dark and Tinted app icons, the generic app icon, and Clock numerals from the iOS 18.0 IPSW (22A3354). The repository also includes the Settings `GraphicIcons` catalog in `layout/`. The `test-*.sh` scripts check icon processing, caches, and wallpaper profiles.

The tests pass on macOS 26.7.1 (Apple silicon) with the Xcode Command Line Tools.

If your setup differs, you may want to point your LLM agent at the script and ask it to check the tools and SDK paths on your machine.
