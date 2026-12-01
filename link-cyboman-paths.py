#!/usr/bin/env python3
"""Point OptiScaler.ini at the cyboman FSR files, using the Wine Z: drive path."""
import pathlib
import sys

PATH_KEYS = {
    "FfxDx12Path": "amd_fidelityfx_dx12.dll",
    "FfxDx12SRPath": "amd_fidelityfx_upscaler_dx12.dll",
    "FfxDx12FGPath": "amd_fidelityfx_framegeneration_dx12.dll",
}


def build_wine_path(path):
    return "Z:" + str(path).replace("/", "\\")


def main():
    fsr_dir = pathlib.Path(sys.argv[1])
    ini_file = pathlib.Path(sys.argv[2])
    lines = ini_file.read_text(errors="surrogateescape").splitlines(keepends=True)

    for key, dll_name in PATH_KEYS.items():
        dll_path = fsr_dir / dll_name
        if not dll_path.exists():
            continue

        for index, line in enumerate(lines):
            if line.startswith(key + " = "):
                lines[index] = f"{key} = {build_wine_path(dll_path)}\n"

    ini_file.write_text("".join(lines), errors="surrogateescape")


if __name__ == "__main__":
    main()
