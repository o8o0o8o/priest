# route-sources.jq — decide which sources are relevant for a task
# Input: {manifest: <obj>, task: "<string>"}
# Output: {sources: [...], reason: "...", pattern_matched: "...", primary_profile: "..."}

. as $input |
(
  $input.task
  | ascii_downcase
  | gsub("[^a-z0-9 -]"; "")
) as $task_normalized |

# Find first matching pattern
(
  $input.manifest.routing.patterns[]
  | select($task_normalized | test(.match))
  | .
) as $matched |

if ($matched | length > 0) then
  # Extract profile from source ids
  (
    $input.manifest.sources[]
    | select(.id as $id | $matched.sources[] | select(. == $id))
    | .profile
  ) as $profiles |
  (
    [$profiles] | if any(. == "acme") then "acme" else "local" end
  ) as $profile |
  {
    sources: $matched.sources,
    reason: $matched.reason,
    pattern_matched: $matched.match,
    primary_profile: $profile
  }
else
  {
    sources: $input.manifest.routing.fallback,
    reason: "No pattern matched; using fallback",
    pattern_matched: "none",
    primary_profile: "local"
  }
end
