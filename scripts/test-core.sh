#!/bin/bash
# Compiles BankManager/Core with the tests and runs them against the RealBank sample account.
set -euo pipefail
cd "$(dirname "$0")/.."
out="$(mktemp -d)/core-tests"
swiftc -O -o "$out" BankManager/Core/*.swift Tests/main.swift
"$out" "Tests/Fixtures/Compte Exemple.rbk"
