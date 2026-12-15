#!/usr/bin/env python3
"""Set Monster Hunter Wilds launch options in Steam's localconfig.vdf."""
import pathlib
import re
import sys

MONSTER_HUNTER_WILDS_APP_ID = "2246340"
KEY_PATTERN = re.compile(r'^\s*"([^"]+)"(?:\s*("|\{))?')


def calculate_brace_depth_change(line):
    brace_depth = 0
    is_quoted = False
    is_escaped = False
    for char in line:
        if is_quoted:
            if is_escaped:
                is_escaped = False
            elif char == "\\":
                is_escaped = True
            elif char == '"':
                is_quoted = False
        elif char == '"':
            is_quoted = True
        elif char == "{":
            brace_depth += 1
        elif char == "}":
            brace_depth -= 1
    return brace_depth


def patch_launch_options(path, launch_options):
    text = path.read_text(errors="surrogateescape")
    lines = text.splitlines(keepends=True)
    escaped_options = launch_options.replace("\\", "\\\\").replace('"', '\\"')
    brace_depth = 0
    application_brace_depth = None
    is_application_pending = False
    is_game_application_block = False
    change_count = 0
    for index, line in enumerate(lines):
        stripped_line = line.strip()
        if is_application_pending and stripped_line.startswith("{"):
            application_brace_depth = brace_depth + 1
            is_application_pending = False
            brace_depth += calculate_brace_depth_change(line)

            continue

        if is_application_pending and stripped_line:
            is_application_pending = False
        match = KEY_PATTERN.match(line)
        if application_brace_depth is not None and brace_depth == application_brace_depth and match and match.group(1) == "LastPlayed":
            is_game_application_block = True
        if application_brace_depth is None and match and match.group(1) == MONSTER_HUNTER_WILDS_APP_ID:
            is_game_application_block = False
            is_application_pending = match.group(2) != "{"
            if not is_application_pending:
                application_brace_depth = brace_depth + 1
        elif application_brace_depth is not None and brace_depth == application_brace_depth and match and match.group(1) == "LaunchOptions":
            indentation = line[: len(line) - len(line.lstrip())]
            previous_launch_options = re.search(r'"LaunchOptions"\s+"(.*)"\s*$', line)
            if previous_launch_options and previous_launch_options.group(1) not in ("", escaped_options):
                print(f"warning: replaced existing launch options (backed up): {previous_launch_options.group(1)}", file=sys.stderr)
            lines[index] = f'{indentation}"LaunchOptions"\t\t"{escaped_options}"\n'
            change_count += 1
        brace_depth += calculate_brace_depth_change(line)
        if application_brace_depth is None or brace_depth >= application_brace_depth:
            continue

        # A game never given launch options has none, and only its app block holds LastPlayed.
        if not change_count and is_game_application_block:
            indentation = line[: len(line) - len(line.lstrip())] + "\t"
            lines[index] = f'{indentation}"LaunchOptions"\t\t"{escaped_options}"\n' + line
            change_count += 1
        application_brace_depth = None
    if not change_count:
        return False
    path.write_text("".join(lines), errors="surrogateescape")
    return True


def main():
    if len(sys.argv) != 3:
        raise SystemExit("usage: steam-launch-options.py VDF LAUNCH_OPTIONS")
    path = pathlib.Path(sys.argv[1])
    if patch_launch_options(path, sys.argv[2]):
        print(f"updated launch options in {path}")
        return 0
    print(f"no Wilds launch options entry found in {path}", file=sys.stderr)
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
