#!/bin/bash
# Open the URL produced by XCTest through the simulator's real system handler.
set -euo pipefail
device=$1
runner=$2
request=$3
expected=$4
while true; do
  container=$(xcrun simctl get_app_container "$device" "$runner" data 2>/dev/null) || container=""
  if [[ -n "$container" && -f "$container/tmp/$request" ]]; then
    url=$(cat "$container/tmp/$request")
    if [[ "$url" != "$expected" ]]; then
      echo "The test requested an unexpected URL." >&2
      exit 1
    fi
    # XCTest may reinstall the Debug host when attaching to the Release test.
    if [[ -n "${5:-}" ]] && xcrun simctl get_app_container "$device" "$5" app >/dev/null 2>&1; then
      xcrun simctl uninstall "$device" "$5"
    fi
    echo "Opening the requested task link through iOS."
    xcrun simctl openurl "$device" "$url"
    exit
  fi
  sleep 1
done
