#!/bin/sh
set -eu

script=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")

(
    SSH_AUTH_SOCK=/tmp/other-agent
    XDG_RUNTIME_DIR='/tmp/runtime with spaces'
    . "$script"
    test "$SSH_AUTH_SOCK" = '/tmp/runtime with spaces/wsl-ssh-agent.sock'
    sh -c 'test "$SSH_AUTH_SOCK" = "$1"' sh "$SSH_AUTH_SOCK"
)

(
    unset XDG_RUNTIME_DIR SSH_AUTH_SOCK
    . "$script"
    test "$SSH_AUTH_SOCK" = "/run/user/$(id -u)/wsl-ssh-agent.sock"
)

