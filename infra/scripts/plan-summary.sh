#!/usr/bin/env bash
# Usage: plan-summary.sh <plan.json>   (output of `terraform show -json tfplan`)
# Prints a markdown summary with resource ADDRESSES and actions only. No resource IDs, subscription IDs or values,
# so it is safe to post as a PR comment in a public repository.
set -euo pipefail
plan_json="${1:?plan json required}"

jq -r '
  def act: .change.actions | join("+");
  [.resource_changes[] | select((.change.actions | . != ["no-op"] and . != ["read"]))] as $c
  | "Summary: " + ([$c[] | select(act == "create")] | length | tostring) + " to create, "
    + ([$c[] | select(act == "update")] | length | tostring) + " to update, "
    + ([$c[] | select(act | test("delete"))] | length | tostring) + " to destroy or replace.\n",
    (if ([$c[] | select((act | test("delete")) and (.type == "azurerm_api_management"))] | length) > 0
     then "> **WARNING: this plan destroys or replaces azurerm_api_management (30-60+ minutes, downtime, new private IP).**\n" else "" end),
    (if ([$c[] | select(act | test("delete"))] | length) > 0
     then "**Deletes / replacements:**\n" + ([$c[] | select(act | test("delete")) | "- `" + .address + "` (" + act + ")"] | join("\n")) + "\n" else "" end),
    "| Action | Address |\n|---|---|",
    ($c[] | "| " + act + " | `" + .address + "` |")
' "$plan_json"
