#!/bin/sh
set -eu
cd "$(dirname "$0")"
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
swiftc -frontend -parse NX/*.swift
plutil -lint -- NX.xcodeproj/project.pbxproj
swiftc NX/OBD.swift Tests/main.swift -o "$dir/unit"
"$dir/unit"
swiftc NX/OBD.swift Tests/TCP/main.swift -o "$dir/client"
python3 Tests/mock.py "$dir/client"

if [ "$(uname -s)" = Darwin ]; then
    swiftc NX/OBD.swift NX/Reader.swift Tests/Lab/main.swift -o "$dir/lab"
    cat NX/Reader.swift Tests/Replay/Transport.swift > "$dir/Reader.swift"
    swiftc NX/OBD.swift "$dir/Reader.swift" Tests/Replay/main.swift -o "$dir/replay"
    python3 Tests/Replay/elm.py "$dir/replay" &
    replay_pid=$!
    mkdir "$dir/simulator"
    sh Tests/Simulator/run.sh "$dir/simulator" &
    simulator_pid=$!
    lab_status=0
    "$dir/lab" || lab_status=$?
    wait "$replay_pid" || lab_status=$?
    wait "$simulator_pid" || lab_status=$?
    exit "$lab_status"
fi
