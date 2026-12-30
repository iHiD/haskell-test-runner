#!/usr/bin/env bash

# Synopsis:
# Test bin/build-program.sh and bin/run-program.sh by running the programs in
# program-tests/ with a stand-in for the caller on the other end of the two named pipes.

# Output:
# Outputs what differs from the expected calls, output and exit codes.

# Example:
# ./bin/run-program-tests.sh

exit_code=0
work_dir=$(mktemp -d)

# Copies a program's folder to a folder that can be written to, and builds it there.
# $1: program folder
build_program() {
    program_dir="${work_dir}/$(basename "$1")"
    cp -R "$1" "${program_dir}"
    rm -f "${work_dir}/build_calls"
    mkfifo "${work_dir}/build_calls"
    cat "${work_dir}/build_calls" > "${work_dir}/build_events" &
    reader=$!
    # The build opens the pipe once for each write, so this end stays open until it has finished.
    exec 7> "${work_dir}/build_calls"
    INTEROP_CALLS="${work_dir}/build_calls" bin/build-program.sh "${program_dir}" > "${work_dir}/build_output" 2>&1
    build_exit_code=$?
    exec 7>&-
    wait "${reader}"
}

# Prints the events that the build sent, after @launched, one per line, with tabs as spaces.
build_events() {
    grep -v '^@launched' "${work_dir}/build_events" | tr '\t' ' '
}

# Prints the error events that the run sent, with tabs as spaces.
error_events() {
    grep '^@error' "${work_dir}/received" | tr '\t' ' ' | sed 's/ *$//'
}

# Runs the built program, records each line it sends, and answers each one with the given reply.
# $1: reply to each call
run_program() {
    rm -f "${work_dir}/calls" "${work_dir}/replies"
    mkfifo "${work_dir}/calls" "${work_dir}/replies"
    : > "${work_dir}/received"

    INTEROP_CALLS="${work_dir}/calls" INTEROP_REPLIES="${work_dir}/replies" \
        bin/run-program.sh "${program_dir}" > "${work_dir}/output" 2>&1 &
    program=$!

    # A program that never opens the pipes would leave these opens waiting, so they run in the background.
    (
        # The replies pipe opens for reading and writing, so a program that never opens it doesn't block the reads.
        exec 3< "${work_dir}/calls" 4<> "${work_dir}/replies"
        while IFS= read -r call <&3; do
            echo "${call}" >> "${work_dir}/received"
            case "${call}" in @*) continue ;; esac
            case "${call}" in
                program_started*) printf 'ok\n' >&4 ;;
                *) printf '%b\n' "$1" >&4 ;;
            esac
        done
    ) &
    caller=$!

    wait "${program}"
    program_exit_code=$?
    # The caller may still be reading the last events.
    sleep 0.2
    kill "${caller}" 2> /dev/null
    wait "${caller}" 2> /dev/null
}

check() {
    if [[ "$2" != "$3" ]]; then
        echo "$1: expected '$3', got '$2'"
        exit_code=1
    fi
}

echo "maze: the program builds"
build_program program-tests/maze
check "maze: build exit code" "${build_exit_code}" 0
check "maze: build output" "$(cat "${work_dir}/build_output")" ""

echo "maze: comparing the calls to expected_calls.txt"
run_program 'ok\ttrue'
diff "${work_dir}/received" program-tests/maze/expected_calls.txt || exit_code=1
check "maze: exit code" "${program_exit_code}" 0
check "maze: output" "$(cat "${work_dir}/output")" ""

echo "maze: a failed call stops the program"
run_program 'error\tYou walked into a wall'
check "maze, failed call: calls" "$(tr '\n\t' ', ' < "${work_dir}/received")" "@launched tests.results_per_test programs.stdout programs.executed_lines programs.structured_errors programs.stdout_per_line,@line_started 5,@line_started 6,program_started 0,move 6,"
check "maze, failed call: exit code" "${program_exit_code}" 1

echo "maze: a done reply ends the program"
run_program 'done'
check "maze, done: calls" "$(tr '\n\t' ', ' < "${work_dir}/received")" "@launched tests.results_per_test programs.stdout programs.executed_lines programs.structured_errors programs.stdout_per_line,@line_started 5,@line_started 6,program_started 0,move 6,"
check "maze, done: exit code" "${program_exit_code}" 0

echo "warnings: the build shows the warnings about the student's own code"
build_program program-tests/warnings
check "warnings: build exit code" "${build_exit_code}" 0
check "warnings: warning lines" "$(grep 'warning:' "${work_dir}/build_output")" "Main.hs:5:7: warning: [-Wunused-local-binds]"
check "warnings: traced build" "$([[ -e "${program_dir}/build/traced/built" ]] && echo built)" "built"

echo "does-not-compile: the compiler's error and exit code come back"
build_program program-tests/does-not-compile
check "does-not-compile: build exit code" "${build_exit_code}" 1
grep -q "Main.hs:2:[0-9]*: error" "${work_dir}/build_output" || {
    echo "does-not-compile: the build output has no compile error for line 2"
    cat "${work_dir}/build_output"
    exit_code=1
}

check "does-not-compile: events" "$(build_events | cut -d ' ' -f 1-5)" "@error_raised compile 2 GHC-88464 Variable"

echo "does-not-compile: a program that was never built doesn't run"
run_program 'ok'
check "does-not-compile: exit code" "${program_exit_code}" 1

echo "trace: comparing the events to expected_events.txt"
build_program program-tests/trace
check "trace: build exit code" "${build_exit_code}" 0
run_program 'ok'
check "trace: exit code" "${program_exit_code}" 0
diff "${work_dir}/received" program-tests/trace/expected_events.txt || exit_code=1

echo "syntax-error: the build sends the parse error"
build_program program-tests/syntax-error
check "syntax-error: build exit code" "${build_exit_code}" 1
check "syntax-error: events" "$(build_events | cut -d ' ' -f 1-4)" "@error_raised syntax 4 GHC-58481"

echo "runtime-error: the program sends the error and its stack"
build_program program-tests/runtime-error
check "runtime-error: build exit code" "${build_exit_code}" 0
run_program 'ok'
check "runtime-error: exit code" "${program_exit_code}" 1
check "runtime-error: events" "$(error_events | sed 's/ raw .*//')" "@error_raised runtime 5 ErrorCall too far start_column 17
@error_frame_added 5 Main.hs walk
@error_frame_added 11 Main.hs"

echo "stdout: each print is sent with its line"
build_program program-tests/stdout
check "stdout: build exit code" "${build_exit_code}" 0
run_program 'ok'
check "stdout: exit code" "${program_exit_code}" 0
check "stdout: events" "$(grep '^@stdout_written' "${work_dir}/received")" "$(printf '@stdout_written\t8\ta\\tb\n@stdout_written\t9\t3\\n\n@stdout_written\t10\t4\\n\n@stdout_written\t10\t5\\n\n@stdout_written\t4\tfrom a helper\\n\n@stdout_written\t12\tto stdout\\n')"
check "stdout: output" "$(cat "${work_dir}/output")" "to stderr"

rm -r "${work_dir}"
exit ${exit_code}
