#!/usr/bin/env bash
# Sourced by the isolated comparison driver. Never print raw helper output.
explore_verify() {
  LC_ALL=C MV_ENTRY="$2" MV_ROOT="$1/vault" awk -F '\t' \
    -f "$here/verify-explore.awk" "$1/graph" "$1/proof" "$3"
}
