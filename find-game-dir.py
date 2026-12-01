#!/usr/bin/env python3
"""Print the Monster Hunter Wilds folder from Steam's library list, or nothing."""
import pathlib
import re
import sys

APP_ID = "2246340"
DEFAULT_FOLDER = "MonsterHunterWilds"


def list_steam_roots(home):
    return [
        home / ".steam/steam",
        home / ".local/share/Steam",
        home / ".var/app/com.valvesoftware.Steam/.local/share/Steam",
    ]


def list_libraries(home):
    roots = list_steam_roots(home)
    libraries = list(roots)

    for root in roots:
        for library_file in (root / "config/libraryfolders.vdf", root / "steamapps/libraryfolders.vdf"):
            if not library_file.is_file():
                continue

            text = library_file.read_text(errors="replace")
            libraries += [pathlib.Path(path) for path in re.findall(r'"path"\s+"([^"]+)"', text)]

    return libraries


# The appmanifest names the real install folder, which can differ from the default.
def find_game_dir(library):
    manifest = library / f"steamapps/appmanifest_{APP_ID}.acf"
    if not manifest.is_file():
        return None

    folder_match = re.search(r'"installdir"\s+"([^"]+)"', manifest.read_text(errors="replace"))
    folder = folder_match.group(1) if folder_match else DEFAULT_FOLDER
    game_dir = library / "steamapps/common" / folder

    return game_dir if (game_dir / "MonsterHunterWilds.exe").is_file() else None


def main():
    home = pathlib.Path(sys.argv[1])

    for library in list_libraries(home):
        game_dir = find_game_dir(library)
        if game_dir:
            print(game_dir)

            return


if __name__ == "__main__":
    main()
