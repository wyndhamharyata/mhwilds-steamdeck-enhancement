#!/usr/bin/env python3
"""Write the measured More graphics options settings into its config files."""
import json
import pathlib
import sys

CULLING_AMOUNT = 7
MEASURED_SETTINGS = {
    "culling_amount": CULLING_AMOUNT,
    "mesh_lod_bias": 1,
    "speedtree_lod_bias": 2,
    "speedtree_min_lod": 5,
    "texture_sampler_bias": 1.016,
    "object_culling_ratio": 24,
    "disable_shadows": False,
    "shadow_quality": 218,
    "shadow_filter": True,
    "ambient_lighting_quality": 7,
    "effect_density": 0.465,
    "weapon_effects": True,
    "disable_footprints": True,
    "disable_all_particles": False,
}


def main():
    detail_config = pathlib.Path(sys.argv[1])
    culling_config = pathlib.Path(sys.argv[2])
    settings = json.loads(detail_config.read_text()) if detail_config.exists() else {}

    settings.update(MEASURED_SETTINGS)
    detail_config.write_text(json.dumps(settings, indent=4) + "\n")
    culling_config.write_text(f"{CULLING_AMOUNT}\n")


if __name__ == "__main__":
    main()
