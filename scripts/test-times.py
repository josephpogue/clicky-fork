#!/usr/bin/env python3
"""Print `test-gate-time: <file> <seconds>` for each test file in swift-testing event streams.

Arguments are the JSON Lines files written by `swift test --event-stream-output-path`.
Tests run in parallel, so a file's time is the wall-clock time during which at least one
of its tests was running, not the sum of its tests' durations.
"""
import json
import os
import sys


def main(stream_paths):
    intervals_by_file = {}
    for stream_path in stream_paths:
        file_by_test_id = {}
        started_at_by_test_id = {}
        with open(stream_path, encoding="utf-8") as stream:
            for line in stream:
                record = json.loads(line)
                payload = record["payload"]
                if record["kind"] == "test" and payload["kind"] == "function":
                    file_by_test_id[payload["id"]] = os.path.relpath(payload["sourceLocation"]["_filePath"])
                elif record["kind"] == "event" and payload.get("testID") in file_by_test_id:
                    test_id = payload["testID"]
                    if payload["kind"] == "testStarted":
                        started_at_by_test_id[test_id] = payload["instant"]["absolute"]
                    elif payload["kind"] == "testEnded" and test_id in started_at_by_test_id:
                        interval = (started_at_by_test_id.pop(test_id), payload["instant"]["absolute"])
                        intervals_by_file.setdefault(file_by_test_id[test_id], []).append(interval)

    for test_file, intervals in sorted(intervals_by_file.items()):
        busy_seconds = 0.0
        covered_until = float("-inf")
        for started_at, ended_at in sorted(intervals):
            busy_seconds += max(0.0, ended_at - max(started_at, covered_until))
            covered_until = max(covered_until, ended_at)
        print(f"test-gate-time: {test_file} {busy_seconds:.3f}")


if __name__ == "__main__":
    main(sys.argv[1:])
