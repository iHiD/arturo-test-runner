#!/usr/bin/env sh

# Synopsis:
# Run a program once.

# Arguments:
# $1: path to the folder that holds the program, with main.art in it

# Environment:
# INTEROP_CALLS: path to a named pipe that the program writes its calls to
# INTEROP_REPLIES: path to a named pipe that the program reads the replies from

# Output:
# The program's own output. Exits with the program's exit code.

# Example:
# ./bin/run-program.sh path/to/program/folder/

if [ -z "$1" ]; then
    echo "usage: ./bin/run-program.sh path/to/program/folder/"
    exit 1
fi

# The program inherits this open end of the calls pipe, so a caller that reads
# the pipe until it closes also reads the program's calls.
if [ -n "${INTEROP_CALLS:-}" ]; then
    exec 9> "${INTEROP_CALLS}"
    printf '@launched\ttests.results_per_test\ttests.task_ids\tprograms.stdout\tprograms.executed_lines\tprograms.structured_errors\tprograms.stdout_per_line\n' >&9
fi

# The image's Arturo is built with arturo/worlds.patch, which sends events on the calls pipe.
# This one turns on @line_started, @variable_changed and @lines_stopped.
export WORLDS_LINES=1
# This one turns on @error_raised and @error_frame_added.
export WORLDS_ERRORS=1
# This one sends each print as @stdout_written, in place of writing it to stdout.
export WORLDS_STDOUT=1

cd "$1" || exit 1

# Arturo reads a whole file at a time, and can't read one line from a pipe that stays open.
# So the program gets the replies pipe as its standard input, and reads each reply with `input`.
exec arturo main.art < "${INTEROP_REPLIES:-/dev/null}"
