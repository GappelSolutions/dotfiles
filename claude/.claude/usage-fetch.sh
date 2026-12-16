#!/usr/bin/env bash
# Prints {five_hour, seven_day: {utilization, resets_at}} for the statusline and hooks/usage-limit.sh,
# empty on failure. With the llm-proxy key (WSL): the pool, mean utilization over its Claude accounts
# and the soonest reset. Without: this login's own account.
key="$HOME/.secrets/ensor/llm-proxy-key"
if [ -r "$key" ]; then
  curl -sf --max-time 3 -u "laptop:$(<"$key")" https://dev.ensor.com/llm/usage 2>/dev/null | jq -ce '
    [.accounts[] | select(.provider == "claude" and .ok)] | select(length > 0)
    | def pool(w): {utilization: (map(.[w].used // 0) | add / length), resets_at: (map(.[w].resets_at // empty) | min)};
      {five_hour: pool("five_hour"), seven_day: pool("seven_day")}' 2>/dev/null
else
  token=$(jq -r '.claudeAiOauth.accessToken // empty' ~/.claude/.credentials.json 2>/dev/null)
  [ -n "$token" ] || exit 0
  curl -s --max-time 3 -H "Authorization: Bearer $token" -H "anthropic-beta: oauth-2025-04-20" \
    https://api.anthropic.com/api/oauth/usage 2>/dev/null
fi
