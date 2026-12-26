#!/usr/bin/env python3
"""Remove OLED hardware values from the shipped config for Steam Deck LCD."""

import sys
from pathlib import Path

SKIPPED_SECTIONS = {"[CPU]", "[Render/Adapter]", "[Render/Display]"}
SKIPPED_KEYS = ("FullScreenDisplayModeIndex", "FullScreenDisplayMode")
LCD_OPTISCALER_FRAMERATE_LIMIT = "FramerateLimit = 58.400002"


def strip_config_ini(text):
    result = []
    skip_section = False
    for line in text.splitlines(keepends=True):
        stripped = line.strip()
        if stripped.startswith("[") and stripped.endswith("]"):
            skip_section = stripped in SKIPPED_SECTIONS
            if skip_section:
                continue
        if skip_section:
            continue
        if any(stripped.startswith(key + "=") for key in SKIPPED_KEYS):
            continue
        result.append(line)
    return "".join(result)


def set_lcd_framerate_limit(text):
    lines = text.splitlines(keepends=True)
    for index, line in enumerate(lines):
        if line.strip().startswith("FramerateLimit") and "=" in line:
            lines[index] = LCD_OPTISCALER_FRAMERATE_LIMIT + "\n"
            return "".join(lines)
    raise ValueError("FramerateLimit not found in OptiScaler.ini")


def verify_lcd_config(text):
    for marker in ('[CPU]', '[Render/Adapter]', '[Render/Display]'):
        if marker in text:
            raise ValueError("LCD config still contains section " + marker)
    for line in text.splitlines():
        stripped = line.strip()
        if any(stripped.startswith(key + "=") for key in SKIPPED_KEYS):
            raise ValueError("LCD config still contains key " + stripped)
    for marker in ('[Graphics]', '[RenderConfig]', '[RenderDeviceDirectX12]'):
        if marker not in text:
            raise ValueError("LCD config lost section " + marker)


def main():
    if len(sys.argv) not in (2, 3):
        raise SystemExit("usage: strip-lcd-config.py config.ini [OptiScaler.ini]")
    config_path = Path(sys.argv[1])
    stripped_config = strip_config_ini(config_path.read_text(encoding="utf-8", errors="surrogateescape"))
    verify_lcd_config(stripped_config)
    config_path.write_text(stripped_config, encoding="utf-8", errors="surrogateescape")
    if len(sys.argv) == 3:
        optiscaler_path = Path(sys.argv[2])
        optiscaler_path.write_text(set_lcd_framerate_limit(
            optiscaler_path.read_text(encoding="utf-8", errors="surrogateescape")),
            encoding="utf-8", errors="surrogateescape")


if __name__ == "__main__":
    main()
