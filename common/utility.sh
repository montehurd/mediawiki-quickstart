#!/bin/bash

set -eu

# Path of the buffer holding the most recent step's output. Non-verbose mode
# renders each line of a step's output as a single progress dot, so without
# this the text is gone by the time a step turns out to have failed. $$ is the
# invoking shell's PID even inside the pipeline subshell verboseOrDotPerLine
# runs in, so the writer and its caller always agree on the path. The uid keeps
# the host and the container's root/non-root steps out of each other's files
_step_output_buffer() {
  local dir="${TMPDIR:-/tmp}"
  echo "${dir%/}/mediawiki-quickstart-step-$(id -u)-$$.log"
}

# Print a step failure along with the output verboseOrDotPerLine buffered for
# it. Returns 0 so callers keep deciding for themselves whether to return or
# exit, which matters under 'set -e'
reportStepFailure() {
  local message="$1"
  local RED='\033[0;31m'
  local NC='\033[0m'
  local buffer
  buffer="$(_step_output_buffer)"
  printf "${RED}%s${NC}\n" "$message"
  if [ -s "$buffer" ]; then
    printf "${RED}Output of the failed step:${NC}\n"
    cat "$buffer"
  fi
  return 0
}

# snippet for testing verboseOrDotPerLine, add "VERBOSE=1 " before "bash" to test it in verbose mode
# bash -c 'source ./common/utility.sh && (echo "This is a test" && sleep 2 && echo "cha cha") | verboseOrDotPerLine "Hi there" "optional message with THIS=that test, and OTHER=123 test"'
verboseOrDotPerLine() {
  local title="$1"
  local additional_msg="${2:-}"
  local prefix="${3:-}"
  local GREEN='\033[0;32m'
  local BLUE='\033[0;34m'
  local NC='\033[0m'
  local msg=""
  local start_time=$(date +%s)

  highlight_key_value_pairs() {
    echo "$1" | sed -E "s/([A-Za-z_][A-Za-z0-9_]*=[^ ,)]+)/\\${BLUE}\1\\${NC}/g"
  }

  if [ -n "$title" ]; then
    if [ "${VERBOSE:-0}" != "1" ]; then
      msg="use VERBOSE=1 to see full output"
    fi
    if [ -n "$additional_msg" ]; then
      if [ -n "$msg" ]; then
        msg+=", $additional_msg"
      else
        msg="$additional_msg"
      fi
    fi
    if [ -n "$msg" ]; then
      msg=" ($(highlight_key_value_pairs "$msg"))"
    fi
    echo
    echo -e "${GREEN}${title}${NC}${msg}"
  fi

  local buffer
  buffer="$(_step_output_buffer)"

  if [ "${VERBOSE:-0}" = "1" ]; then
    # Verbose output already reaches the screen, so there is nothing to buffer.
    # Removing rather than truncating leaves no empty file behind per shell, and
    # still keeps an earlier step's buffer from being reported as this step's
    rm -f "$buffer" 2>/dev/null || true

    if [ -n "$prefix" ]; then
      awk -v prefix="$prefix" -v GREEN="$GREEN" -v NC="$NC" 'BEGIN {
          RS = "\r|\n"
          LINE_PREFIX = GREEN prefix NC " "
      }
      {
          print LINE_PREFIX $0
          fflush()
      }'
    else
      cat
    fi
  else
    # Truncate so a buffer left by an earlier step, or by an earlier run that
    # happened to get this PID, is never reported as this step's output. A step
    # whose output cannot be buffered still has to render
    if ! : >"$buffer" 2>/dev/null; then
      buffer="/dev/null"
    fi

    tee "$buffer" | (echo && cat) | while IFS= read -r line || [ -n "$line" ]; do
      if [[ $line =~ ^($'\E'\[[0-9;]*m) ]]; then
        # Capture any ANSI escape codes at the beginning of the line
        color_code="${BASH_REMATCH[1]}"
        # Print the dot with the captured color code
        printf "%s▪${NC}" "${color_code}"
      else
        printf "▪"
      fi
    done
    echo
  fi
  print_duration_since_start "$start_time" "\033[32m⏲\033[0m %02d:%02d"
}

get_response_code() {
  # shellcheck disable=SC2005
  echo "$(curl --write-out '%{http_code}' --silent --output /dev/null "$1")"
}

open_url_with_linux_browser() {
  local url
  url="$1"
  if command -v google-chrome &>/dev/null; then
    google-chrome "$url" &>/dev/null &
    return 0
  elif command -v chromium &>/dev/null; then
    chromium "$url" &>/dev/null &
    return 0
  fi
  if command -v xdg-open &>/dev/null; then
    xdg-open "$url" &>/dev/null
    return 0
  fi
  return 1
}

open_url_when_available() {
  local error_message
  local url
  url="$1"
  wait_until_url_available "$url"
  error_message="Unable to automatically open '$url', try opening it in a browser"
  if [[ "$OSTYPE" == "darwin"* ]]; then
    # macOS system
    open ${2:+-a "$2"} "$url" || echo "$error_message"
  elif [[ "$(uname -r)" == *microsoft* ]]; then
    if [ -f /mnt/c/WINDOWS/System32/WindowsPowerShell/v1.0/powershell.exe ]; then
      /mnt/c/WINDOWS/System32/WindowsPowerShell/v1.0/powershell.exe -Command "Start-Process '$url'"
    else
      echo "powershell.exe not found."
    fi
  elif [[ "$OSTYPE" == linux* ]]; then
    # Linux system
    open_url_with_linux_browser "$url" || echo "$error_message"
  else
    echo "$error_message"
    echo "Unsupported operating system"
  fi
}

wait_until_url_available() {
  local url
  local max_wait
  local elapsed_time
  url="$1"
  max_wait="${2:-}" # Provide a default value for max_wait if $2 is not set (unset means we want infinite wait)
  elapsed_time=0
  while ! [[ "$(get_response_code "$url")" =~ ^(200|301)$ ]]; do
    echo "Response code for '$url' is: $(get_response_code "$url")"
    sleep 1
    if [ -n "$max_wait" ]; then
      ((elapsed_time++))
      if [ "$elapsed_time" -ge "$max_wait" ]; then
        printf "\e[31mTimed out waiting for '$url' to be available\e[0m\n"
        return 1
      fi
    fi
  done
  sleep 1
}

confirm_action() {
  local prompt_message
  prompt_message="$1"
  local force_mode
  force_mode=${FORCE:-""}
  if [[ "$force_mode" == "1" ]] || [[ "$force_mode" == "true" ]]; then
    return 0
  else
    read -p "${prompt_message} (Y/n)? " -n 1 -r
    echo
    if [[ -z "$REPLY" || "$REPLY" =~ ^[Yy]$ ]]; then
      return 0
    fi
    return 1
  fi
}

print_force_mode_notification_if_necessary() {
  local force_mode
  force_mode=${FORCE:-""}
  local skip_countdown
  skip_countdown=${SKIP_COUNTDOWN:-""}
  local interrupted
  interrupted=0
  if [[ "$force_mode" != "1" ]] && [[ "$force_mode" != "true" ]]; then
    return 0
  fi
  if [[ "$skip_countdown" == "1" ]] || [[ "$skip_countdown" == "true" ]]; then
    return 0
  fi
  handle_interrupt() {
    interrupted=1
    # Clear the line to remove any partial countdown message
    echo -ne "\r\033[K"
    # Show cursor and add a new line for clean exit
    echo -ne "\033[?25h\n"
    echo 'Fresh install canceled'
    exit
  }
  # Trap the interrupt signal (Control-C) and call handle_interrupt
  trap handle_interrupt SIGINT
  echo -ne "\033[?25l"
  for i in {10..1}; do
    echo -ne "\r\033[K\033[33mStarting fresh install in $i seconds. Press Control-c to cancel\033[0m"
    sleep 1
    if [[ $interrupted -eq 1 ]]; then
      return
    fi
  done
  # Clear the line before displaying the final message
  echo -ne "\r\033[K"
  echo -ne "\033[?25h"
  echo 'Starting fresh install...'
  # Reset the trap to default behavior
  trap - SIGINT
}

# Prints how many days old a package version must be before it is installed
min_package_age_days() {
  local days="${MIN_PACKAGE_AGE_DAYS:-7}"
  if ! [[ "$days" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
    echo "MIN_PACKAGE_AGE_DAYS must be a number of days, such as 3, or 0 to turn it off" >&2
    return 1
  fi
  echo "$days"
}

# Usage: print_duration_since_start start_time [format]
print_duration_since_start() {
  local start
  start=$1
  local format
  format=${2:-"Execution time: %d minutes, %d seconds."} # Use provided format, or default if not provided
  local end
  end=$(date +%s)
  local duration
  duration=$((end - start))
  local minutes
  minutes=$((duration / 60))
  local seconds
  seconds=$((duration % 60))
  # shellcheck disable=SC2059
  printf "$format\n" "$minutes" "$seconds"
}

_yq() {
  # Lets us use yq on the host even if it's not been installed
  # but avoids trying to do docker-in-docker in our containers
  # where we have installed yq
  if command -v yq >/dev/null 2>&1; then
    echo "$2" | yq eval "$1" -
  else
    # Mount the input rather than pipe it: 'docker run -i' can lose the
    # stdin EOF, leaving yq waiting forever
    local input status=0
    input=$(mktemp) || return 1
    echo "$2" >"$input"
    # Capture through '||' so a failure under set -e still reaches the cleanup
    docker run -q --rm -u "$(id -u):$(id -g)" -v "$input:/input.yml:ro" mikefarah/yq:4.54.3@sha256:7834187596ad56fd5a81436114e0b0b9dd54c91bb43946d1f7145b2be5f9c3d2 eval "$1" /input.yml || status=$?
    rm -f "$input"
    return $status
  fi
}

alpine_ansi2html() {
  # Mount the input rather than pipe it: 'docker run -i' can lose the
  # stdin EOF, leaving the container waiting forever
  local input status=0
  input=$(mktemp) || return 1
  cat >"$input"
  docker run --platform linux/amd64 --rm -u "$(id -u):$(id -g)" -v "$input:/input.log:ro" --entrypoint sh \
    ghcr.io/montehurd/mediawiki-docker-images/ansi2html:latest -c 'ansi2html < /input.log' || status=$?
  rm -f "$input"
  return $status
}

# parallel_process - Executes multiple commands in parallel with visual output grouping
#
# Usage:
#   parallel_process "$(cat <<EOF
#   ls -la | grep "^d"
#   echo 'hello' && sleep 2 && echo 'world'
#   find . -name '*.txt' | sort | head -n 5
#   sleep 3 && ps aux | grep bash
#   EOF
#   )"
#
# Takes a multiline string where each line is a command to execute.
# Commands run in parallel (up to number of CPU cores).
# Each line of output is prefixed with |N| where N is the command's index.
# Commands can contain pipes, redirections and other shell constructs.
# Output order is not guaranteed due to parallel execution.
#
parallel_process() {
  awk '{printf "\033[32m:\033[34m%d\033[32m:\033[0m %s\n", NR-1, $0}' <<<"$1"
  local num_procs=$(getconf _NPROCESSORS_ONLN)
  awk '{printf "%d:%s%c", NR-1, $0, 0}' <<<"$1" |
    xargs -0 -P "$num_procs" -n1 bash -c '
      IFS=: read -r index cmd <<< "$1"
      # Pure bash prefixer: awk is unusable here because Debian mawk buffers
      # its INPUT until the buffer fills or EOF, so lines from long-running
      # jobs (e.g. clone retries) would not appear until the job exits, and
      # an output fflush() cannot help. bash read is unbuffered on pipes
      eval "$cmd" 2>&1 | while IFS= read -r line || [ -n "$line" ]; do
        printf "\033[32m|%s|\033[0m %s\n" "$index" "$line"
      done
    ' _
}

# map_gerrit_to_github() {
#   local url=$1
#   local name
#   case $url in
#     */core.git)
#       echo "https://github.com/wikimedia/mediawiki.git"
#       ;;
#     */extensions/*)
#       name=${url##*/}
#       echo "https://github.com/wikimedia/mediawiki-extensions-${name%.git}"
#       ;;
#     */skins/*)
#       name=${url##*/}
#       echo "https://github.com/wikimedia/mediawiki-skins-${name%.git}"
#       ;;
#   esac
# }

clone_git_repo() {
  local repo_url="$1"
  # repo_url=$(map_gerrit_to_github "$repo_url")
  local target_path="$2"
  local recurse_submodules="$3"
  local branch="${4:-}"
  if [ -z "$target_path" ]; then
    echo "Error: Target path not specified"
    return 1
  fi
  mkdir -p "$target_path"

  local branch_arg=""
  if [ -n "$branch" ]; then
    branch_arg="-b $branch "
  fi
  local recurse_flag=""
  if [ "$recurse_submodules" = true ]; then
    recurse_flag="--recurse-submodules "
  fi
  local clone_depth="--depth=${CLONE_DEPTH:-2} "
  if [ "${CLONE_DEPTH:-1}" -eq 0 ]; then
    clone_depth=""
  fi

  # Identify ourselves per https://meta.wikimedia.org/wiki/User-Agent_policy
  # (default git user agents land in the most restrictive anonymous
  # rate-limit tier)
  local git_user_agent="mediawiki-quickstart (https://gitlab.wikimedia.org/repos/test-platform/mediawiki-quickstart)"

  local max_retries=5
  local attempt=1
  local output
  output=$(mktemp)
  while [ $attempt -le $max_retries ]; do
    # The formatter is the last command in this pipeline and always exits 0,
    # so the pipeline's overall status can't detect a failed clone. Read
    # git's real exit code from PIPESTATUS immediately after the pipeline
    git -c "http.userAgent=${git_user_agent}" clone --progress --single-branch ${branch_arg} ${recurse_flag} ${clone_depth} "${repo_url}" "${target_path}" 2>&1 |
      tee "$output" |
      verboseOrDotPerLine "Git clone ${branch_arg}${recurse_flag}${clone_depth:-full depth}${repo_url} to '${target_path}'" "use CLONE_DEPTH=0 for full depth"
    if [ "${PIPESTATUS[0]}" -eq 0 ]; then
      break
    fi
    # No later attempt can find a branch the repository does not have
    if [ -n "$branch" ] && grep -qF "Remote branch $branch not found" "$output"; then
      rm -f "$output"
      reportStepFailure "Branch '$branch' not found in repository '$repo_url'"
      return 1
    fi
    if [ $attempt -eq $max_retries ]; then
      rm -f "$output"
      reportStepFailure "Failed to clone repository '$repo_url' after $max_retries attempts"
      return 1
    fi
    # Growing backoff (5s, 10s, 20s, ...) gives later attempts a chance to
    # land after a rate-limit window expires. The 0-4s jitter keeps parallel
    # jobs that got throttled at the same moment from all retrying at the
    # same instant
    local retry_delay=$((5 * 2 ** (attempt - 1) + RANDOM % 5))
    echo "Clone attempt $attempt of $max_retries failed, retrying in ${retry_delay} seconds..."
    rm -rf "${target_path:?}/.git" "${target_path:?}"/*
    sleep "$retry_delay"
    attempt=$((attempt + 1))
  done
  rm -f "$output"
  if [ ! -d "$target_path/.git" ]; then
    return 1
  fi

  # If GERRIT_PATCHES environment variable is set, try to fetch and checkout those changes
  if [ -n "${GERRIT_PATCHES:-}" ]; then
    (
      cd "${target_path}" || return 1
      for change_ref in ${GERRIT_PATCHES}; do
        if git fetch origin "${change_ref}" ${clone_depth} 2>/dev/null; then
          branch_name=${change_ref//[^a-zA-Z0-9]/-} # replace all non-alpha-numeric chars with dashes
          git checkout -b "$branch_name" FETCH_HEAD
          break # Stop after first successful fetch/checkout
        fi
      done
    )
  fi

  return 0
}

if [[ "$0" == "${BASH_SOURCE[0]}" ]]; then
  "$@"
fi
