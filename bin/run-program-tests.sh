#!/usr/bin/env bash

# Synopsis:
# Test bin/run-program.sh by running the programs in program-tests with a
# stand-in for the caller on the other end of the two named pipes.

# Output:
# One line per test, and the differences for each test that fails.

# Example:
# ./bin/run-program-tests.sh

set -uo pipefail

# bin/run-program.sh sends this line before the program starts.
launched=$'@launched\ttests.results_per_test\ttests.task_ids\tprograms.stdout\tprograms.executed_lines\tprograms.structured_errors\tprograms.stdout_per_line\n'
exit_code=0

# Runs the program in program-tests/$1, answers each call with the next
# argument (or "ok" once they run out), and sets `calls` to the calls (after
# @launched), `events` to the other events, `output` and `actual_exit_code`.
function run_program {
  local program_dir work_dir line pid
  program_dir="$(realpath "program-tests/${1}")"
  shift
  calls=""
  events=""
  work_dir="$(mktemp -d)"
  mkfifo "${work_dir}/calls" "${work_dir}/replies"

  # The program opens the calls pipe again for each call, so this end keeps
  # both pipes open for reading and writing, and reads until the program ends.
  exec 3<> "${work_dir}/calls" 4<> "${work_dir}/replies"

  INTEROP_CALLS="${work_dir}/calls" INTEROP_REPLIES="${work_dir}/replies" \
    bin/run-program.sh "${program_dir}" > "${work_dir}/output" 2>&1 3<&- 4<&- &
  pid=$!

  while true; do
    if IFS= read -r -t 0.1 line <&3; then
      if [[ "${line}" == @launched* ]]; then
        calls+="${line}"$'\n'
      elif [[ "${line}" == @* ]]; then
        events+="${line}"$'\n'
      else
        calls+="${line}"$'\n'
        printf '%b\n' "${1:-ok}" >&4
        shift || true
      fi
    elif ! kill -0 "${pid}" 2> /dev/null; then
      break
    fi
  done
  exec 3<&- 4<&-

  wait "${pid}"
  actual_exit_code=$?
  output="$(cat "${work_dir}/output")"
}

# Runs the maze program and compares the calls, the output and the exit code.
function check {
  local name="${1}" expected_calls="${2}" expected_output="${3}" expected_exit_code="${4}"
  shift 4
  run_program maze "$@"

  if [[ "${calls}" == "${expected_calls}" && "${output}" == "${expected_output}" && "${actual_exit_code}" == "${expected_exit_code}" ]]; then
    echo "${name}: passed"
  else
    echo "${name}: failed"
    echo "calls: expected $(printf '%q' "${expected_calls}"), got $(printf '%q' "${calls}")"
    echo "output: expected $(printf '%q' "${expected_output}"), got $(printf '%q' "${output}")"
    echo "exit code: expected ${expected_exit_code}, got ${actual_exit_code}"
    exit_code=1
  fi
}

# Runs the program in program-tests/$2 and compares the events it sends.
function check_events {
  local name="${1}" program="${2}" expected_events="${3}"
  shift 3
  run_program "${program}" "$@"

  if [[ "${events}" == "${expected_events}" ]]; then
    echo "${name}: passed"
  else
    echo "${name}: failed"
    echo "events: expected $(printf '%q' "${expected_events}"), got $(printf '%q' "${events}")"
    exit_code=1
  fi
}

check "calls carry their lines and replies reach the program" \
  "${launched}"$'program_started\t23\nmove\t3\ncan_move\t4\nturn_left\t5\n' 'stopped' 3 \
  'ok' 'ok' 'ok\ttrue' 'ok'

check "a false reply takes the other branch" \
  "${launched}"$'program_started\t23\nmove\t3\ncan_move\t4\nturn_right\t7\n' 'stopped' 3 \
  'ok' 'ok' 'ok\tfalse' 'ok'

check "an error reply stops the program with exit code 1" \
  "${launched}"$'program_started\t23\nmove\t3\n' "" 1 \
  'ok' 'error\tYou walked into a wall'

check "a done reply stops the program with exit code 0" \
  "${launched}"$'program_started\t23\nmove\t3\n' "" 0 \
  'ok' 'done'

check_events "lines and variables are sent as they run" lines \
  $'@line_started\t1\n@line_started\t3\n@line_started\t10\n@line_started\t4\n@variable_changed\t4\tn\t2\n@variable_changed\t4\ti\t1\n@line_started\t5\n@variable_changed\t4\ti\t2\n@line_started\t5\n@line_started\t7\n@variable_changed\t10\tsteps\t4\n@line_started\t11\n@line_started\t12\n@variable_changed\t12\txs\t[1 2]\n@line_started\t13\n@variable_changed\t13\txs\t[1 2 3]\n@line_started\t14\n@line_started\t14\n' \
  'ok' 'ok' 'ok' 'ok' 'ok' 'ok\ttrue' 'ok'

# The program runs over 11,000 lines. The runner sends the first 10,000 and then
# @lines_stopped, and the program carries on to its last call.
run_program limit
lines_sent="$(grep -c $'^@line_started\t' <<< "${events}")"
last_event="$(tail -n 1 <<< "${events%$'\n'}")"
if [[ "${lines_sent}" == 10000 && "${last_event}" == $'@lines_stopped\t4' && "${calls}" == *$'move\t5\n' ]]; then
  echo "the line limit stops the line events: passed"
else
  echo "the line limit stops the line events: failed"
  echo "lines sent: expected 10000, got ${lines_sent}"
  echo "last event: expected @lines_stopped 4, got $(printf '%q' "${last_event}")"
  echo "calls: got $(printf '%q' "${calls}")"
  exit_code=1
fi

check_events "a runtime error is sent with its stack" runtime-error \
  $'@line_started\t1\n@line_started\t3\n@line_started\t8\n@line_started\t4\n@variable_changed\t4\tx\t4\n@line_started\t5\n@error_raised\truntime\t5\tArithmetic Error\tDivision by zero\\n\\nTried to divide:\\n    4 :integer\tfile\tmain.art\n@error_frame_added\t5\tmain.art\thalf\n@error_frame_added\t8\tmain.art\t\n'

check_events "a syntax error is sent before anything runs" syntax-error \
  $'@error_raised\tsyntax\t4\tSyntax Error\tCannot parse:\\n    Block\\n\\nMissing:\\n    closing square bracket (`]`)\tfile\tmain.art\n'

# The engine reports a world's error itself, so the program sends none.
run_program maze 'ok' 'error\tYou walked into a wall'
if [[ "${events}" != *@error_raised* ]]; then
  echo "an error reply sends no error event: passed"
else
  echo "an error reply sends no error event: failed"
  echo "events: got $(printf '%q' "${events}")"
  exit_code=1
fi

check_events "each print is sent with its line" prints \
  "$(printf '@line_started\t%s\n' 1 3 7)"$'\n@variable_changed\t7\tsteps\t2\n@line_started\t8\n@stdout_written\t8\tsteps is 2 \\n\n@line_started\t9\n@stdout_written\t9\ta\\ttab\\\\\n@line_started\t10\n@line_started\t4\n@variable_changed\t4\ttext\t"inside"\n@stdout_written\t4\tinside\\n\n@line_started\t11\n@stdout_written\t11\tone\\ntwo\\n\n'

# The maze program's print goes to the pipe. Its last words come from
# `panic.unstyled`, which still writes to stdout.
run_program maze 'ok' 'ok' 'ok\ttrue' 'ok'
if [[ "${events}" == *$'@stdout_written\t9\tfinished\\n\n'* && "${output}" == 'stopped' ]]; then
  echo "the maze program's print is sent: passed"
else
  echo "the maze program's print is sent: failed"
  echo "events: got $(printf '%q' "${events}")"
  echo "output: got $(printf '%q' "${output}")"
  exit_code=1
fi

exit ${exit_code}
