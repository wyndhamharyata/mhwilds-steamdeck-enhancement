#!/usr/bin/env python3
"""Print a file path typed or dropped into Konsole as a plain path."""
import sys
import urllib.parse

FILE_URL_PREFIX = "file://"


# A file dragged into Konsole arrives quoted, as a file:// URL, or with a trailing space.
def main():
    path = sys.argv[1].strip().strip("'\"")

    if path.startswith(FILE_URL_PREFIX):
        path = urllib.parse.unquote(path[len(FILE_URL_PREFIX):])

    print(path)


if __name__ == "__main__":
    main()
