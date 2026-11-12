#!/usr/bin/env bash
# Runs the project's unit tests. Exit 0 = all green.
cd "$(dirname "$0")" && exec python3 -B -m unittest discover -s tests -t . "$@"
