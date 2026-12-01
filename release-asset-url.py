#!/usr/bin/env python3
"""Read a GitHub release JSON on stdin and print the download URL of one asset, or nothing."""
import json
import sys


def main():
    asset_name = sys.argv[1]
    release = json.load(sys.stdin)

    for asset in release["assets"]:
        if asset["name"] == asset_name:
            print(asset["browser_download_url"])

            return


if __name__ == "__main__":
    main()
