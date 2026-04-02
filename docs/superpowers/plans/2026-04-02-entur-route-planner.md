# Entur Route Planner Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add route planning functionality to the Entur skill that displays top 3 route options with detailed legs between two stops.

**Architecture:** New standalone script (plan-route.sh) takes two stop IDs and optional time, calls Journey Planner GraphQL API, parses response to extract route details with legs, formats as hierarchical output showing each route and its segments.

**Tech Stack:** Bash, curl, jq, Entur Journey Planner GraphQL API

---

## File Structure

**New files to create:**
1. `.claude/skills/entur/scripts/plan-route.sh` - Route planning via Journey Planner API with input validation and formatted output

**Files to modify:**
2. `.claude/skills/entur/SKILL.md` - Add route planning query type, update triggers and execution flow
3. `CLAUDE.md` - Add route planning query documentation

---

## Task 1: Create plan-route.sh Script

**Files:**
- Create: `.claude/skills/entur/scripts/plan-route.sh`

- [ ] **Step 1: Create script skeleton with strict mode and input validation**

```bash
#!/usr/bin/env bash
set -euo pipefail

# Plan routes between two Norwegian public transport stops.
# Globals:
#   None
# Arguments:
#   $1 - Origin stop ID (NSR:StopPlace:XXXXX format)
#   $2 - Destination stop ID (NSR:StopPlace:XXXXX format)
#   $3 - Departure time HH:MM format (optional, defaults to now)
# Outputs:
#   Routes with detailed legs to STDOUT
#   Error messages to STDERR
# Returns:
#   0 on success (even if no routes)
#   1 on validation or API failure

main() {
  if [[ $# -lt 2 || $# -gt 3 ]]; then
    echo "Error: Usage: $0 \"NSR:StopPlace:XXXXX\" \"NSR:StopPlace:XXXXX\" [HH:MM]" >&2
    exit 1
  fi

  local origin_id="$1"
  local destination_id="$2"
  local departure_time="${3:-}"

  # Validate origin stop ID
  if [[ ! "${origin_id}" =~ ^NSR:StopPlace:[0-9]+$ ]]; then
    echo "Error: Invalid origin stop ID format. Expected: NSR:StopPlace:XXXXX" >&2
    exit 1
  fi

  # Validate destination stop ID
  if [[ ! "${destination_id}" =~ ^NSR:StopPlace:[0-9]+$ ]]; then
    echo "Error: Invalid destination stop ID format. Expected: NSR:StopPlace:XXXXX" >&2
    exit 1
  fi

  # Validate origin != destination
  if [[ "${origin_id}" == "${destination_id}" ]]; then
    echo "Error: Origin and destination must be different" >&2
    exit 1
  fi

  # Validate departure time format if provided
  if [[ -n "${departure_time}" ]]; then
    if [[ ! "${departure_time}" =~ ^[0-9]{2}:[0-9]{2}$ ]]; then
      echo "Error: Invalid time format. Expected: HH:MM (e.g., 15:30)" >&2
      exit 1
    fi

    # Validate hour and minute ranges
    local hour minute
    hour=$(echo "${departure_time}" | cut -d: -f1)
    minute=$(echo "${departure_time}" | cut -d: -f2)

    if [[ ${hour#0} -gt 23 ]]; then
      echo "Error: Hour must be between 00 and 23" >&2
      exit 1
    fi

    if [[ ${minute#0} -gt 59 ]]; then
      echo "Error: Minute must be between 00 and 59" >&2
      exit 1
    fi
  fi

  echo "Validated: ${origin_id} to ${destination_id}"
}

main "$@"
```

- [ ] **Step 2: Test input validation**

```bash
# Make script executable
chmod +x .claude/skills/entur/scripts/plan-route.sh

# Test valid input with 2 arguments
./.claude/skills/entur/scripts/plan-route.sh "NSR:StopPlace:59872" "NSR:StopPlace:62339"
# Expected: "Validated: NSR:StopPlace:59872 to NSR:StopPlace:62339"

# Test valid input with time
./.claude/skills/entur/scripts/plan-route.sh "NSR:StopPlace:59872" "NSR:StopPlace:62339" "15:30"
# Expected: "Validated: NSR:StopPlace:59872 to NSR:StopPlace:62339"

# Test same origin and destination (should fail)
./.claude/skills/entur/scripts/plan-route.sh "NSR:StopPlace:59872" "NSR:StopPlace:59872"
# Expected: Error message to STDERR, exit code 1

# Test invalid origin ID (should fail)
./.claude/skills/entur/scripts/plan-route.sh "INVALID" "NSR:StopPlace:62339"
# Expected: Error message to STDERR, exit code 1

# Test invalid time format (should fail)
./.claude/skills/entur/scripts/plan-route.sh "NSR:StopPlace:59872" "NSR:StopPlace:62339" "25:99"
# Expected: Error message to STDERR, exit code 1

# Test missing arguments (should fail)
./.claude/skills/entur/scripts/plan-route.sh "NSR:StopPlace:59872"
# Expected: Usage message to STDERR, exit code 1
```

- [ ] **Step 3: Add API call function**

Add this function before `main`:

```bash
# Call Entur Journey Planner API to plan routes.
# Globals:
#   None
# Arguments:
#   $1 - Origin stop ID
#   $2 - Destination stop ID
#   $3 - Departure time ISO 8601 format (optional)
# Outputs:
#   JSON response to STDOUT
#   Error messages to STDERR
# Returns:
#   0 on success
#   1 on API failure
call_journey_planner_api() {
  local origin="$1"
  local destination="$2"
  local datetime="${3:-}"
  local endpoint="https://api.entur.io/journey-planner/v3/graphql"

  # Build GraphQL query
  local graphql_query
  if [[ -n "${datetime}" ]]; then
    graphql_query=$(cat <<EOF
{
  "query": "query { trip(from: {place: \\"${origin}\\"}, to: {place: \\"${destination}\\"}, dateTime: \\"${datetime}\\", numTripPatterns: 3) { tripPatterns { startTime endTime duration legs { mode fromPlace { name } toPlace { name } line { publicCode } aimedStartTime aimedEndTime } } } }"
}
EOF
)
  else
    graphql_query=$(cat <<EOF
{
  "query": "query { trip(from: {place: \\"${origin}\\"}, to: {place: \\"${destination}\\"}, numTripPatterns: 3) { tripPatterns { startTime endTime duration legs { mode fromPlace { name } toPlace { name } line { publicCode } aimedStartTime aimedEndTime } } } }"
}
EOF
)
  fi

  local response
  if ! response=$(curl -s -X POST "${endpoint}" \
    -H "Content-Type: application/json" \
    -H "ET-Client-Name: skill-entur" \
    -d "${graphql_query}"); then
    echo "Error: Failed to call Journey Planner API" >&2
    return 1
  fi

  # Check for errors in response
  if echo "${response}" | jq -e '.errors' > /dev/null 2>&1; then
    echo "Error: API returned errors: $(echo "${response}" | jq -r '.errors[0].message')" >&2
    return 1
  fi

  echo "${response}"
}
```

Update `main` to call the API:

```bash
main() {
  if [[ $# -lt 2 || $# -gt 3 ]]; then
    echo "Error: Usage: $0 \"NSR:StopPlace:XXXXX\" \"NSR:StopPlace:XXXXX\" [HH:MM]" >&2
    exit 1
  fi

  local origin_id="$1"
  local destination_id="$2"
  local departure_time="${3:-}"

  # Validate origin stop ID
  if [[ ! "${origin_id}" =~ ^NSR:StopPlace:[0-9]+$ ]]; then
    echo "Error: Invalid origin stop ID format. Expected: NSR:StopPlace:XXXXX" >&2
    exit 1
  fi

  # Validate destination stop ID
  if [[ ! "${destination_id}" =~ ^NSR:StopPlace:[0-9]+$ ]]; then
    echo "Error: Invalid destination stop ID format. Expected: NSR:StopPlace:XXXXX" >&2
    exit 1
  fi

  # Validate origin != destination
  if [[ "${origin_id}" == "${destination_id}" ]]; then
    echo "Error: Origin and destination must be different" >&2
    exit 1
  fi

  # Validate departure time format if provided
  local iso_datetime=""
  if [[ -n "${departure_time}" ]]; then
    if [[ ! "${departure_time}" =~ ^[0-9]{2}:[0-9]{2}$ ]]; then
      echo "Error: Invalid time format. Expected: HH:MM (e.g., 15:30)" >&2
      exit 1
    fi

    # Validate hour and minute ranges
    local hour minute
    hour=$(echo "${departure_time}" | cut -d: -f1)
    minute=$(echo "${departure_time}" | cut -d: -f2)

    if [[ ${hour#0} -gt 23 ]]; then
      echo "Error: Hour must be between 00 and 23" >&2
      exit 1
    fi

    if [[ ${minute#0} -gt 59 ]]; then
      echo "Error: Minute must be between 00 and 59" >&2
      exit 1
    fi

    # Convert to ISO 8601 format with current date and timezone
    local current_date
    current_date=$(date +"%Y-%m-%d")
    iso_datetime="${current_date}T${departure_time}:00+02:00"
  fi

  # Call API
  local response
  if ! response=$(call_journey_planner_api "${origin_id}" "${destination_id}" "${iso_datetime}"); then
    exit 1
  fi

  echo "${response}"
}

main "$@"
```

- [ ] **Step 4: Test API call**

```bash
# Test with Oslo S to Lillestrøm
./.claude/skills/entur/scripts/plan-route.sh "NSR:StopPlace:59872" "NSR:StopPlace:62339"
# Expected: JSON response with tripPatterns array
```

- [ ] **Step 5: Add parsing and formatting functions**

Add these functions before `main`:

```bash
# Format duration from seconds to human-readable format.
# Globals:
#   None
# Arguments:
#   $1 - Duration in seconds
# Outputs:
#   Formatted duration to STDOUT (e.g., "2h 15m" or "45m")
# Returns:
#   0 always
format_duration() {
  local seconds="$1"
  local hours=$((seconds / 3600))
  local minutes=$(((seconds % 3600) / 60))

  if [[ ${hours} -gt 0 ]]; then
    echo "${hours}h ${minutes}m"
  else
    echo "${minutes}m"
  fi
}

# Parse and format routes from API response.
# Globals:
#   None
# Arguments:
#   stdin - JSON response from API
# Outputs:
#   Formatted routes to STDOUT
# Returns:
#   0 on success
parse_and_format_routes() {
  local json_input
  json_input=$(cat)

  # Check if tripPatterns exist
  local trip_count
  trip_count=$(echo "${json_input}" | jq -r '.data.trip.tripPatterns | length')

  if [[ "${trip_count}" == "0" || "${trip_count}" == "null" ]]; then
    echo "No routes found"
    return 0
  fi

  # Process each trip pattern (up to 3)
  for ((i=0; i<trip_count && i<3; i++)); do
    echo ""
    echo "Route $((i+1)):"

    # Extract overall trip info
    local start_time end_time duration legs_count
    start_time=$(echo "${json_input}" | jq -r ".data.trip.tripPatterns[${i}].startTime" \
      | sed 's/[+-][0-9][0-9]:[0-9][0-9]$//' | sed 's/Z$//' \
      | awk -F'T' '{print $2}' | cut -d: -f1,2)
    end_time=$(echo "${json_input}" | jq -r ".data.trip.tripPatterns[${i}].endTime" \
      | sed 's/[+-][0-9][0-9]:[0-9][0-9]$//' | sed 's/Z$//' \
      | awk -F'T' '{print $2}' | cut -d: -f1,2)
    duration=$(echo "${json_input}" | jq -r ".data.trip.tripPatterns[${i}].duration")
    legs_count=$(echo "${json_input}" | jq -r ".data.trip.tripPatterns[${i}].legs | length")

    local formatted_duration
    formatted_duration=$(format_duration "${duration}")
    local transfers=$((legs_count - 1))

    printf "  Depart: %s  |  Arrive: %s  |  Duration: %s  |  Transfers: %d\n" \
      "${start_time}" "${end_time}" "${formatted_duration}" "${transfers}"
    echo ""

    # Process each leg
    for ((j=0; j<legs_count; j++)); do
      local leg_start leg_end mode from_place to_place line_code

      leg_start=$(echo "${json_input}" | jq -r ".data.trip.tripPatterns[${i}].legs[${j}].aimedStartTime" \
        | sed 's/[+-][0-9][0-9]:[0-9][0-9]$//' | sed 's/Z$//' \
        | awk -F'T' '{print $2}' | cut -d: -f1,2)
      leg_end=$(echo "${json_input}" | jq -r ".data.trip.tripPatterns[${i}].legs[${j}].aimedEndTime" \
        | sed 's/[+-][0-9][0-9]:[0-9][0-9]$//' | sed 's/Z$//' \
        | awk -F'T' '{print $2}' | cut -d: -f1,2)
      mode=$(echo "${json_input}" | jq -r ".data.trip.tripPatterns[${i}].legs[${j}].mode")
      from_place=$(echo "${json_input}" | jq -r ".data.trip.tripPatterns[${i}].legs[${j}].fromPlace.name")
      to_place=$(echo "${json_input}" | jq -r ".data.trip.tripPatterns[${i}].legs[${j}].toPlace.name")
      line_code=$(echo "${json_input}" | jq -r ".data.trip.tripPatterns[${i}].legs[${j}].line.publicCode // \"\"")

      # Format line display
      local line_display
      if [[ -n "${line_code}" && "${line_code}" != "null" ]]; then
        line_display="${line_code} (${mode})"
      else
        line_display="${mode}"
      fi

      printf "  %s - %s  |  %-15s  |  %s → %s\n" \
        "${leg_start}" "${leg_end}" "${line_display}" "${from_place}" "${to_place}"
    done
  done
}
```

Update `main` to use the parsing function:

```bash
main() {
  if [[ $# -lt 2 || $# -gt 3 ]]; then
    echo "Error: Usage: $0 \"NSR:StopPlace:XXXXX\" \"NSR:StopPlace:XXXXX\" [HH:MM]" >&2
    exit 1
  fi

  local origin_id="$1"
  local destination_id="$2"
  local departure_time="${3:-}"

  # Validate origin stop ID
  if [[ ! "${origin_id}" =~ ^NSR:StopPlace:[0-9]+$ ]]; then
    echo "Error: Invalid origin stop ID format. Expected: NSR:StopPlace:XXXXX" >&2
    exit 1
  fi

  # Validate destination stop ID
  if [[ ! "${destination_id}" =~ ^NSR:StopPlace:[0-9]+$ ]]; then
    echo "Error: Invalid destination stop ID format. Expected: NSR:StopPlace:XXXXX" >&2
    exit 1
  fi

  # Validate origin != destination
  if [[ "${origin_id}" == "${destination_id}" ]]; then
    echo "Error: Origin and destination must be different" >&2
    exit 1
  fi

  # Validate departure time format if provided
  local iso_datetime=""
  if [[ -n "${departure_time}" ]]; then
    if [[ ! "${departure_time}" =~ ^[0-9]{2}:[0-9]{2}$ ]]; then
      echo "Error: Invalid time format. Expected: HH:MM (e.g., 15:30)" >&2
      exit 1
    fi

    # Validate hour and minute ranges
    local hour minute
    hour=$(echo "${departure_time}" | cut -d: -f1)
    minute=$(echo "${departure_time}" | cut -d: -f2)

    if [[ ${hour#0} -gt 23 ]]; then
      echo "Error: Hour must be between 00 and 23" >&2
      exit 1
    fi

    if [[ ${minute#0} -gt 59 ]]; then
      echo "Error: Minute must be between 00 and 59" >&2
      exit 1
    fi

    # Convert to ISO 8601 format with current date and timezone
    local current_date
    current_date=$(date +"%Y-%m-%d")
    iso_datetime="${current_date}T${departure_time}:00+02:00"
  fi

  # Call API
  local response
  if ! response=$(call_journey_planner_api "${origin_id}" "${destination_id}" "${iso_datetime}"); then
    exit 1
  fi

  # Parse and format results
  echo "${response}" | parse_and_format_routes
}

main "$@"
```

- [ ] **Step 6: Test complete script**

```bash
# Test with Oslo S to Lillestrøm (depart now)
./.claude/skills/entur/scripts/plan-route.sh "NSR:StopPlace:59872" "NSR:StopPlace:62339"
# Expected: 3 routes with Route 1/2/3 headers and detailed legs

# Test with specific time
./.claude/skills/entur/scripts/plan-route.sh "NSR:StopPlace:59872" "NSR:StopPlace:62339" "15:30"
# Expected: 3 routes departing around 15:30

# Verify route format
./.claude/skills/entur/scripts/plan-route.sh "NSR:StopPlace:59872" "NSR:StopPlace:62339" | head -10
# Expected: Should see "Route 1:", "Depart:", "Arrive:", etc.

# Test with distant locations (Oslo to Bergen)
./.claude/skills/entur/scripts/plan-route.sh "NSR:StopPlace:59872" "NSR:StopPlace:58366"
# Expected: 3 routes with multiple legs showing transfers
```

- [ ] **Step 7: Commit plan-route.sh**

```bash
git add .claude/skills/entur/scripts/plan-route.sh
git commit -m "feat: add plan-route.sh for journey planning

- Input validation for origin, destination, and optional time
- Journey Planner API integration with ET-Client-Name header
- Parse trip patterns and legs from GraphQL response
- Format duration as human-readable (Xh Ym)
- Display routes with detailed legs for each segment
- Support both 'depart now' and specific departure times"
```

---

## Task 2: Update Claude Skill for Route Planning

**Files:**
- Modify: `.claude/skills/entur/SKILL.md`

- [ ] **Step 1: Update frontmatter description**

Change line 3 from:

```yaml
description: Query Norwegian public transport departures, search for stops, and check service disruptions using Entur API. Use when user asks about trains, buses, departures from Norwegian locations, wants to search for stops/stations, or check for disruptions/delays.
```

To:

```yaml
description: Query Norwegian public transport departures, search for stops, check service disruptions, and plan routes using Entur API. Use when user asks about trains, buses, departures from Norwegian locations, wants to search for stops/stations, check for disruptions/delays, or plan trips between stops.
```

- [ ] **Step 2: Add route planning trigger keywords**

After line 18 (after disruption keywords), add:

```markdown
- User wants to plan a trip or route between two stops
- Keywords: "plan trip", "route from", "how do I get to", "travel from", "journey from", "plan journey", "trip planner"
```

- [ ] **Step 3: Update execution flow to add route planning query type**

Replace "Step 1: Understand User Intent" section (lines 26-32) with:

```markdown
### Step 1: Understand User Intent

Determine if the user wants:
1. **Departures** - show upcoming departures from a stop
2. **Search only** - just find and display matching stops
3. **Disruptions** - show current service disruptions across Norway
4. **Route Planning** - plan a trip between two stops

If disruptions requested, skip to Step 4 (Get Disruptions).
If route planning requested, skip to Step 5 (Plan Route).
Otherwise, proceed to Step 2 (Search for Stop).
```

- [ ] **Step 4: Add new Step 5 for route planning**

After the existing "Step 4: Get Disruptions" section (after line 99), add:

```markdown
### Step 5: Plan Route (if requested)

Extract the origin and destination stop names from the user's query.

**Search for Origin:**

Run the search script with origin name:

```bash
./.claude/skills/entur/scripts/search-stop.sh "ORIGIN_NAME"
```

**Handle origin matches:**
- No matches: Inform user, suggest different search term
- One match: Use that stop ID
- Multiple matches: Show table, ask user to select

**Search for Destination:**

Run the search script with destination name:

```bash
./.claude/skills/entur/scripts/search-stop.sh "DESTINATION_NAME"
```

**Handle destination matches:**
- No matches: Inform user, suggest different search term
- One match: Use that stop ID
- Multiple matches: Show table, ask user to select

**Get Routes:**

Extract departure time from query (optional, default to "now" if not specified).

If time provided, validate it's in HH:MM format (00:00 to 23:59).

Run the route planning script:

```bash
./.claude/skills/entur/scripts/plan-route.sh "ORIGIN_ID" "DESTINATION_ID" ["HH:MM"]
```

**Handle results:**

- **Routes found:** Present the formatted routes with detailed legs to the user.

- **No routes found:** Inform the user that no routes were found between the origin and destination. Suggest checking if both stops are valid or trying a different time.

**Error handling:**

- If the script exits with code 1, read STDERR and explain the error to the user
- If the error indicates network/API issues, suggest trying again later
- If origin == destination, explain that origin and destination must be different
```

- [ ] **Step 5: Add route planning example**

After "Example 4: Disruption Query" (after line 171), add:

```markdown
**Example 5: Route Planning Query**

```
User: "How do I get from Oslo S to Lillestrøm at 15:30?"

Claude:
[runs ./.claude/skills/entur/scripts/search-stop.sh "Oslo S"]
Origin: Oslo S (NSR:StopPlace:59872)

[runs ./.claude/skills/entur/scripts/search-stop.sh "Lillestrøm"]
Destination: Lillestrøm stasjon (NSR:StopPlace:62339)

[runs ./.claude/skills/entur/scripts/plan-route.sh "NSR:StopPlace:59872" "NSR:StopPlace:62339" "15:30"]

Top 3 routes from Oslo S to Lillestrøm stasjon:

Route 1:
  Depart: 15:30  |  Arrive: 15:52  |  Duration: 22m  |  Transfers: 0

  15:30 - 15:52  |  R10 (rail)  |  Oslo S → Lillestrøm stasjon

Route 2:
  Depart: 15:45  |  Arrive: 16:07  |  Duration: 22m  |  Transfers: 0

  15:45 - 16:07  |  R12 (rail)  |  Oslo S → Lillestrøm stasjon

Route 3:
  Depart: 16:00  |  Arrive: 16:22  |  Duration: 22m  |  Transfers: 0

  16:00 - 16:22  |  R14 (rail)  |  Oslo S → Lillestrøm stasjon
```
```

- [ ] **Step 6: Update Notes section**

Change line 175 from:

```markdown
- Scripts are in `.claude/skills/entur/scripts/` directory and must be executable (search-stop.sh, get-departures.sh, get-disruptions.sh)
```

To:

```markdown
- Scripts are in `.claude/skills/entur/scripts/` directory and must be executable (search-stop.sh, get-departures.sh, get-disruptions.sh, plan-route.sh)
```

- [ ] **Step 7: Test SKILL.md changes**

```bash
# Verify file is valid markdown
cat .claude/skills/entur/SKILL.md | head -10
# Expected: Should see updated frontmatter with route planning mentioned

# Verify all examples are present
grep -c "Example" .claude/skills/entur/SKILL.md
# Expected: 5 (was 4, now 5 with route planning example)

# Verify Step 5 exists
grep "Step 5:" .claude/skills/entur/SKILL.md
# Expected: Should find "Step 5: Plan Route"
```

- [ ] **Step 8: Commit SKILL.md update**

```bash
git add .claude/skills/entur/SKILL.md
git commit -m "feat: add route planning to Entur skill

- Update skill description to include route planning
- Add route planning trigger keywords
- Update execution flow with route planning query type
- Add Step 5 for route planning orchestration
- Add Example 5 showing route planning query
- Update notes to list all four scripts"
```

---

## Task 3: Update CLAUDE.md Documentation

**Files:**
- Modify: `CLAUDE.md`

- [ ] **Step 1: Add route planning query type to CLAUDE.md**

After line 109 (after "Disruption Queries" section), add:

```markdown
4. **Route Planning Queries** - "How do I get from Oslo S to Bergen?"
   - Searches for origin and destination stops
   - Gets user selection if multiple matches
   - Displays top 3 routes with detailed legs
   - Supports both 'depart now' and specific departure times (HH:MM)
```

- [ ] **Step 2: Add plan-route.sh to scripts list**

After line 115, add:

```markdown
- `.claude/skills/entur/scripts/plan-route.sh "NSR:StopPlace:XXXXX" "NSR:StopPlace:XXXXX" [HH:MM]` - Plan routes between stops
```

- [ ] **Step 3: Test CLAUDE.md changes**

```bash
# Verify file has all four query types
grep -c "Queries" CLAUDE.md
# Expected: 4 (Departure, Search, Disruption, Route Planning)

# Verify all four scripts listed
grep -c ".sh" CLAUDE.md
# Expected: 4 (search-stop.sh, get-departures.sh, get-disruptions.sh, plan-route.sh)
```

- [ ] **Step 4: Commit CLAUDE.md update**

```bash
git add CLAUDE.md
git commit -m "docs: add route planning query type to CLAUDE.md

- Document route planning as fourth query type
- Add plan-route.sh to scripts list
- Clarify support for both 'depart now' and specific times"
```

---

## Final Verification

- [ ] **Step 1: Verify all files and changes**

```bash
# Verify new script exists and is executable
ls -la .claude/skills/entur/scripts/plan-route.sh
# Expected: -rwxr-xr-x ... plan-route.sh

# Verify all four scripts present
ls -la .claude/skills/entur/scripts/
# Expected: search-stop.sh, get-departures.sh, get-disruptions.sh, plan-route.sh

# Test the new script
./.claude/skills/entur/scripts/plan-route.sh "NSR:StopPlace:59872" "NSR:StopPlace:62339"
# Expected: 3 routes with detailed legs
```

- [ ] **Step 2: Test skill integration conceptually**

```bash
# Verify skill mentions route planning
grep -i "route" .claude/skills/entur/SKILL.md | wc -l
# Expected: Multiple occurrences (at least 15)

# Verify CLAUDE.md mentions all four query types
grep "Queries" CLAUDE.md
# Expected: Should see Departure, Search, Disruption, and Route Planning
```

- [ ] **Step 3: Create final commit if needed**

```bash
# Check for any uncommitted changes
git status
# If there are uncommitted changes, review and commit
```

---

## Completion

All tasks complete. The implementation includes:

1. ✅ `.claude/skills/entur/scripts/plan-route.sh` - Route planning with Journey Planner API, detailed legs, formatted output
2. ✅ Updated `.claude/skills/entur/SKILL.md` - Route planning query type, triggers, execution flow, Example 5
3. ✅ Updated `CLAUDE.md` - Route planning query documentation

The Entur skill now supports four query types: departures, stop search, disruption checking, and route planning.
