# Entur API Skill Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a Claude Code skill that queries Norwegian public transport departures and searches stops via Entur API using shell scripts.

**Architecture:** Two standalone shell scripts (search-stop.sh, get-departures.sh) handle API calls and formatting, while a Claude skill orchestrates the multi-step workflow (search → selection → departures).

**Tech Stack:** Bash, curl, jq, Entur GraphQL APIs (Geocoder, Journey Planner)

---

## File Structure

**New files to create:**
1. `scripts/search-stop.sh` - Stop search via Geocoder API with input validation and table output
2. `scripts/get-departures.sh` - Departures via Journey Planner API with input validation and table output
3. `.claude/skills/entur.md` - Claude skill definition with trigger conditions and orchestration logic

---

## Task 1: Create search-stop.sh Script

**Files:**
- Create: `scripts/search-stop.sh`

- [ ] **Step 1: Create script skeleton with strict mode and input validation**

```bash
#!/usr/bin/env bash
set -euo pipefail

# Search for Norwegian public transport stops by name.
# Globals:
#   None
# Arguments:
#   $1 - Stop name to search for (1-200 chars, Norwegian chars, numbers, spaces, hyphens, apostrophes, commas, periods)
# Outputs:
#   Table of matching stops to STDOUT
#   Error messages to STDERR
# Returns:
#   0 on success (even if no results)
#   1 on validation or API failure

main() {
  if [[ $# -ne 1 ]]; then
    echo "Error: Usage: $0 \"stop name\"" >&2
    exit 1
  fi

  local stop_name="$1"

  # Validate input
  if [[ ! "${stop_name}" =~ ^[a-zA-Z0-9æøåÆØÅ\ \'\-\,\.]{1,200}$ ]]; then
    echo "Error: Invalid stop name. Use only letters, numbers, spaces, hyphens, apostrophes, commas, periods (max 200 chars)" >&2
    exit 1
  fi

  echo "Validated: ${stop_name}"
}

main "$@"
```

- [ ] **Step 2: Test input validation**

```bash
# Make script executable
chmod +x scripts/search-stop.sh

# Test valid input
./scripts/search-stop.sh "Oslo S"
# Expected: "Validated: Oslo S"

# Test Norwegian characters
./scripts/search-stop.sh "Trøndelag"
# Expected: "Validated: Trøndelag"

# Test with numbers and comma
./scripts/search-stop.sh "Storgata 1, Oslo"
# Expected: "Validated: Storgata 1, Oslo"

# Test invalid characters (should fail)
./scripts/search-stop.sh "Oslo; rm -rf /"
# Expected: Error message to STDERR, exit code 1

# Test too long (should fail)
./scripts/search-stop.sh "$(printf 'a%.0s' {1..201})"
# Expected: Error message to STDERR, exit code 1

# Test no arguments (should fail)
./scripts/search-stop.sh
# Expected: Usage message to STDERR, exit code 1
```

- [ ] **Step 3: Add API call function**

Replace the `main` function with:

```bash
# Call Entur Geocoder API to search for stops.
# Globals:
#   None
# Arguments:
#   $1 - Search query
# Outputs:
#   JSON response to STDOUT
#   Error messages to STDERR
# Returns:
#   0 on success
#   1 on API failure
call_geocoder_api() {
  local query="$1"
  local endpoint="https://api.entur.io/geocoder/v1/graphql"

  local graphql_query
  graphql_query=$(cat <<EOF
{
  "query": "query { geocoder { search(text: \"${query}\") { features { properties { id name locality category } } } } }"
}
EOF
)

  local response
  if ! response=$(curl -s -X POST "${endpoint}" \
    -H "Content-Type: application/json" \
    -H "ET-Client-Name: skill-entur" \
    -d "${graphql_query}"); then
    echo "Error: Failed to call Geocoder API" >&2
    return 1
  fi

  # Check for errors in response
  if echo "${response}" | jq -e '.errors' > /dev/null 2>&1; then
    echo "Error: API returned errors: $(echo "${response}" | jq -r '.errors[0].message')" >&2
    return 1
  fi

  echo "${response}"
}

main() {
  if [[ $# -ne 1 ]]; then
    echo "Error: Usage: $0 \"stop name\"" >&2
    exit 1
  fi

  local stop_name="$1"

  # Validate input
  if [[ ! "${stop_name}" =~ ^[a-zA-Z0-9æøåÆØÅ\ \'\-\,\.]{1,200}$ ]]; then
    echo "Error: Invalid stop name. Use only letters, numbers, spaces, hyphens, apostrophes, commas, periods (max 200 chars)" >&2
    exit 1
  fi

  # Call API
  local response
  if ! response=$(call_geocoder_api "${stop_name}"); then
    exit 1
  fi

  echo "${response}"
}

main "$@"
```

- [ ] **Step 4: Test API call**

```bash
# Test with Oslo S
./scripts/search-stop.sh "Oslo S"
# Expected: JSON response with features array

# Check if jq is available
jq --version
# Expected: jq version info
```

- [ ] **Step 5: Add result filtering and formatting**

Add these functions before `main`:

```bash
# Filter API results to only include stop places.
# Globals:
#   None
# Arguments:
#   stdin - JSON response from API
# Outputs:
#   Filtered JSON to STDOUT
# Returns:
#   0 on success
filter_stop_places() {
  jq -r '.data.geocoder.search.features
    | map(select(.properties.category == "onstreetBus" or .properties.category == "railStation"))
    | .[]
    | [.properties.id, .properties.name, .properties.locality] | @tsv'
}

# Format results as a table.
# Globals:
#   None
# Arguments:
#   stdin - TSV data (id, name, locality)
# Outputs:
#   Formatted table to STDOUT
# Returns:
#   0 always
format_table() {
  {
    printf "%-30s %-25s %-20s\n" "ID" "NAME" "LOCALITY"
    while IFS=$'\t' read -r id name locality; do
      printf "%-30s %-25s %-20s\n" "${id}" "${name}" "${locality}"
    done
  }
}
```

Update `main` to use these functions:

```bash
main() {
  if [[ $# -ne 1 ]]; then
    echo "Error: Usage: $0 \"stop name\"" >&2
    exit 1
  fi

  local stop_name="$1"

  # Validate input
  if [[ ! "${stop_name}" =~ ^[a-zA-Z0-9æøåÆØÅ\ \'\-\,\.]{1,200}$ ]]; then
    echo "Error: Invalid stop name. Use only letters, numbers, spaces, hyphens, apostrophes, commas, periods (max 200 chars)" >&2
    exit 1
  fi

  # Call API
  local response
  if ! response=$(call_geocoder_api "${stop_name}"); then
    exit 1
  fi

  # Filter and format results
  echo "${response}" | filter_stop_places | format_table
}

main "$@"
```

- [ ] **Step 6: Test complete script**

```bash
# Test with Oslo S
./scripts/search-stop.sh "Oslo S"
# Expected: Table with matching stops

# Test with ambiguous name
./scripts/search-stop.sh "oslo"
# Expected: Table with multiple Oslo stops

# Test with Norwegian characters
./scripts/search-stop.sh "Ålesund"
# Expected: Table with Ålesund stops

# Test with no results
./scripts/search-stop.sh "nonexistent place xyz"
# Expected: Table header only (no data rows), exit code 0

# Test with network issue (disconnect network if possible)
# Expected: Error message to STDERR, exit code 1
```

- [ ] **Step 7: Commit search-stop.sh**

```bash
git add scripts/search-stop.sh
git commit -m "feat: add search-stop.sh for Entur stop search

- Input validation with Norwegian character support
- Geocoder API integration with ET-Client-Name header
- Filter results to stop places only
- Format output as aligned table"
```

---

## Task 2: Create get-departures.sh Script

**Files:**
- Create: `scripts/get-departures.sh`

- [ ] **Step 1: Create script skeleton with strict mode and input validation**

```bash
#!/usr/bin/env bash
set -euo pipefail

# Fetch departures from a Norwegian public transport stop.
# Globals:
#   None
# Arguments:
#   $1 - Stop place ID (NSR:StopPlace:XXXXXX format)
#   $2 - Time window in minutes (1-180)
# Outputs:
#   Table of departures to STDOUT
#   Error messages to STDERR
# Returns:
#   0 on success (even if no departures)
#   1 on validation or API failure

main() {
  if [[ $# -ne 2 ]]; then
    echo "Error: Usage: $0 \"NSR:StopPlace:XXXXX\" MINUTES" >&2
    exit 1
  fi

  local stop_id="$1"
  local time_minutes="$2"

  # Validate stop ID
  if [[ ! "${stop_id}" =~ ^NSR:StopPlace:[0-9]+$ ]]; then
    echo "Error: Invalid stop ID format. Expected: NSR:StopPlace:XXXXX" >&2
    exit 1
  fi

  # Validate time window
  if [[ ! "${time_minutes}" =~ ^[0-9]+$ ]]; then
    echo "Error: Time window must be a positive integer" >&2
    exit 1
  fi

  if [[ "${time_minutes}" -lt 1 || "${time_minutes}" -gt 180 ]]; then
    echo "Error: Time window must be between 1 and 180 minutes" >&2
    exit 1
  fi

  echo "Validated: ${stop_id}, ${time_minutes} minutes"
}

main "$@"
```

- [ ] **Step 2: Test input validation**

```bash
# Make script executable
chmod +x scripts/get-departures.sh

# Test valid input
./scripts/get-departures.sh "NSR:StopPlace:59872" 10
# Expected: "Validated: NSR:StopPlace:59872, 10 minutes"

# Test valid input with longer time
./scripts/get-departures.sh "NSR:StopPlace:59872" 30
# Expected: "Validated: NSR:StopPlace:59872, 30 minutes"

# Test invalid stop ID format (should fail)
./scripts/get-departures.sh "INVALID_ID" 10
# Expected: Error message to STDERR, exit code 1

# Test non-integer time (should fail)
./scripts/get-departures.sh "NSR:StopPlace:59872" "abc"
# Expected: Error message to STDERR, exit code 1

# Test time out of range (should fail)
./scripts/get-departures.sh "NSR:StopPlace:59872" 200
# Expected: Error message to STDERR, exit code 1

# Test missing arguments (should fail)
./scripts/get-departures.sh "NSR:StopPlace:59872"
# Expected: Usage message to STDERR, exit code 1
```

- [ ] **Step 3: Add API call function**

Add this function before `main`:

```bash
# Call Entur Journey Planner API to fetch departures.
# Globals:
#   None
# Arguments:
#   $1 - Stop place ID
#   $2 - Time range in seconds
# Outputs:
#   JSON response to STDOUT
#   Error messages to STDERR
# Returns:
#   0 on success
#   1 on API failure
call_journey_planner_api() {
  local stop_id="$1"
  local time_seconds="$2"
  local endpoint="https://api.entur.io/journey-planner/v3/graphql"

  local graphql_query
  graphql_query=$(cat <<EOF
{
  "query": "query { stopPlace(id: \"${stop_id}\") { estimatedCalls(timeRange: ${time_seconds}, numberOfDepartures: 20) { expectedDepartureTime destinationDisplay { frontText } serviceJourney { line { publicCode } transportMode } quay { publicCode } } } }"
}
EOF
)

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
  if [[ $# -ne 2 ]]; then
    echo "Error: Usage: $0 \"NSR:StopPlace:XXXXX\" MINUTES" >&2
    exit 1
  fi

  local stop_id="$1"
  local time_minutes="$2"

  # Validate stop ID
  if [[ ! "${stop_id}" =~ ^NSR:StopPlace:[0-9]+$ ]]; then
    echo "Error: Invalid stop ID format. Expected: NSR:StopPlace:XXXXX" >&2
    exit 1
  fi

  # Validate time window
  if [[ ! "${time_minutes}" =~ ^[0-9]+$ ]]; then
    echo "Error: Time window must be a positive integer" >&2
    exit 1
  fi

  if [[ "${time_minutes}" -lt 1 || "${time_minutes}" -gt 180 ]]; then
    echo "Error: Time window must be between 1 and 180 minutes" >&2
    exit 1
  fi

  # Convert minutes to seconds
  local time_seconds=$((time_minutes * 60))

  # Call API
  local response
  if ! response=$(call_journey_planner_api "${stop_id}" "${time_seconds}"); then
    exit 1
  fi

  echo "${response}"
}

main "$@"
```

- [ ] **Step 4: Test API call**

```bash
# Test with Oslo S (use a real stop ID)
./scripts/get-departures.sh "NSR:StopPlace:59872" 10
# Expected: JSON response with estimatedCalls array
```

- [ ] **Step 5: Add result formatting**

Add these functions before `main`:

```bash
# Parse API results and extract departure info.
# Globals:
#   None
# Arguments:
#   stdin - JSON response from API
# Outputs:
#   TSV data (time, line, destination, platform, mode) to STDOUT
# Returns:
#   0 on success
parse_departures() {
  jq -r '.data.stopPlace.estimatedCalls[]?
    | [
        (.expectedDepartureTime | fromdate | strftime("%H:%M")),
        .serviceJourney.line.publicCode,
        .destinationDisplay.frontText,
        .quay.publicCode,
        .serviceJourney.transportMode
      ] | @tsv'
}

# Format departures as a table.
# Globals:
#   None
# Arguments:
#   stdin - TSV data (time, line, destination, platform, mode)
# Outputs:
#   Formatted table to STDOUT
# Returns:
#   0 always
format_departures_table() {
  {
    printf "%-8s %-8s %-25s %-12s %-10s\n" "TIME" "LINE" "DESTINATION" "PLATFORM" "MODE"
    while IFS=$'\t' read -r time line destination platform mode; do
      printf "%-8s %-8s %-25s %-12s %-10s\n" "${time}" "${line}" "${destination}" "${platform}" "${mode}"
    done
  }
}
```

Update `main` to use these functions:

```bash
main() {
  if [[ $# -ne 2 ]]; then
    echo "Error: Usage: $0 \"NSR:StopPlace:XXXXX\" MINUTES" >&2
    exit 1
  fi

  local stop_id="$1"
  local time_minutes="$2"

  # Validate stop ID
  if [[ ! "${stop_id}" =~ ^NSR:StopPlace:[0-9]+$ ]]; then
    echo "Error: Invalid stop ID format. Expected: NSR:StopPlace:XXXXX" >&2
    exit 1
  fi

  # Validate time window
  if [[ ! "${time_minutes}" =~ ^[0-9]+$ ]]; then
    echo "Error: Time window must be a positive integer" >&2
    exit 1
  fi

  if [[ "${time_minutes}" -lt 1 || "${time_minutes}" -gt 180 ]]; then
    echo "Error: Time window must be between 1 and 180 minutes" >&2
    exit 1
  fi

  # Convert minutes to seconds
  local time_seconds=$((time_minutes * 60))

  # Call API
  local response
  if ! response=$(call_journey_planner_api "${stop_id}" "${time_seconds}"); then
    exit 1
  fi

  # Parse and format results
  echo "${response}" | parse_departures | format_departures_table
}

main "$@"
```

- [ ] **Step 6: Test complete script**

```bash
# Test with Oslo S during daytime
./scripts/get-departures.sh "NSR:StopPlace:59872" 10
# Expected: Table with departures (time, line, destination, platform, mode)

# Test with longer time window
./scripts/get-departures.sh "NSR:StopPlace:59872" 30
# Expected: Table with more departures

# Test late at night (no departures expected)
# Run at 2am: ./scripts/get-departures.sh "NSR:StopPlace:59872" 10
# Expected: Table header only (no data rows), exit code 0

# Test with invalid stop ID
./scripts/get-departures.sh "NSR:StopPlace:99999999" 10
# Expected: Either empty table or error from API, handle gracefully
```

- [ ] **Step 7: Commit get-departures.sh**

```bash
git add scripts/get-departures.sh
git commit -m "feat: add get-departures.sh for Entur departures

- Input validation for stop ID and time window
- Journey Planner API integration with ET-Client-Name header
- Parse departure times to HH:MM format
- Format output as aligned table with all required fields"
```

---

## Task 3: Create Claude Skill

**Files:**
- Create: `.claude/skills/entur.md`

- [ ] **Step 1: Create skill with frontmatter and basic structure**

```markdown
---
name: entur
description: Query Norwegian public transport departures and search for stops using Entur API. Use when user asks about trains, buses, departures from Norwegian locations, or wants to search for stops/stations.
---

# Entur - Norwegian Public Transport

Query departures and search stops in Norway's public transport network.

## When to Use

Invoke this skill when:
- User asks about departures, trains, buses from Norwegian locations
- User wants to search for a stop or station by name
- Keywords: "departures", "when is the next", "trains from", "buses from", "search stop", "search station", "find stop", "find station"
- Norwegian place names are mentioned (Oslo, Bergen, Trondheim, etc.)

## Execution Flow

This skill orchestrates a multi-step process using shell scripts.

### Step 1: Understand User Intent

Determine if the user wants:
1. **Departures** - show upcoming departures from a stop
2. **Search only** - just find and display matching stops

### Step 2: Search for Stop

Extract the stop name from the user's query (e.g., "Oslo S", "Bergen stasjon", "Storgata 1, Oslo").

Run the search script:

```bash
./scripts/search-stop.sh "STOP_NAME"
```

**Handle results:**

- **No matches found:** Inform the user that no stops were found. Suggest trying a different search term or being more specific.

- **One match found:** Display the stop name and ID. If the user wants departures, confirm before proceeding. If they only wanted to search, stop here.

- **Multiple matches found:** Display the table of matches. If the user wants departures, ask them to select which stop. If they only wanted to search, stop here.

**Error handling:**

- If the script exits with code 1, read STDERR and explain the error to the user
- If the error indicates network/API issues, suggest trying again later
- If the error is about invalid input, explain what characters are allowed

### Step 3: Get Departures (if requested)

Extract the time window from the user's query. Default to 10 minutes if not specified.

Valid time windows: 1-180 minutes.

Run the departures script with the selected stop ID:

```bash
./scripts/get-departures.sh "NSR:StopPlace:XXXXX" TIME_MINUTES
```

**Handle results:**

- **Departures found:** Present the formatted table to the user.

- **No departures found:** Inform the user that there are no departures in the specified time window. Suggest trying a longer time window.

**Error handling:**

- If the script exits with code 1, read STDERR and explain the error to the user
- If the error indicates network/API issues, suggest trying again later
- If the stop ID is invalid, explain that the stop might not exist or might have been removed

## Examples

**Example 1: Departure Query**

```
User: "Show me trains from Oslo S in the next 20 minutes"

Claude:
[runs ./scripts/search-stop.sh "Oslo S"]

Found: Oslo S (NSR:StopPlace:59872)

[runs ./scripts/get-departures.sh "NSR:StopPlace:59872" 20]

Here are the departures from Oslo S in the next 20 minutes:

TIME     LINE     DESTINATION           PLATFORM     MODE
14:23    L1       Lillestrøm           3            rail
14:30    R10      Eidsvoll             5            rail
14:35    L2       Ski                  2            rail
```

**Example 2: Search Only Query**

```
User: "Search for stops named Oslo"

Claude:
[runs ./scripts/search-stop.sh "Oslo"]

Found these stops:

ID                              NAME                      LOCALITY
NSR:StopPlace:59872            Oslo S                    Oslo
NSR:StopPlace:58366            Oslo Sentralstasjon       Oslo
NSR:StopPlace:58195            Oslo bussterminal         Oslo
```

**Example 3: Ambiguous Stop Name**

```
User: "When is the next bus from Sentrum?"

Claude:
[runs ./scripts/search-stop.sh "Sentrum"]

I found multiple stops matching "Sentrum":

ID                              NAME                      LOCALITY
NSR:StopPlace:58195            Sentrum bussterminal      Oslo
NSR:StopPlace:41314            Sentrum                   Bergen
NSR:StopPlace:42815            Sentrum                   Trondheim

Which stop would you like departures from?
```

## Notes

- Scripts are in `scripts/` directory and must be executable
- Both scripts follow repository shell scripting guidelines
- Default time window is 10 minutes if not specified by user
- Scripts handle errors via exit codes and STDERR
- Always present script output in a readable format to the user
```

- [ ] **Step 2: Create the skill file**

```bash
# Create .claude/skills directory if it doesn't exist
mkdir -p .claude/skills

# Create the skill file with the content above
cat > .claude/skills/entur.md << 'EOF'
---
name: entur
description: Query Norwegian public transport departures and search for stops using Entur API. Use when user asks about trains, buses, departures from Norwegian locations, or wants to search for stops/stations.
---

# Entur - Norwegian Public Transport

Query departures and search stops in Norway's public transport network.

## When to Use

Invoke this skill when:
- User asks about departures, trains, buses from Norwegian locations
- User wants to search for a stop or station by name
- Keywords: "departures", "when is the next", "trains from", "buses from", "search stop", "search station", "find stop", "find station"
- Norwegian place names are mentioned (Oslo, Bergen, Trondheim, etc.)

## Execution Flow

This skill orchestrates a multi-step process using shell scripts.

### Step 1: Understand User Intent

Determine if the user wants:
1. **Departures** - show upcoming departures from a stop
2. **Search only** - just find and display matching stops

### Step 2: Search for Stop

Extract the stop name from the user's query (e.g., "Oslo S", "Bergen stasjon", "Storgata 1, Oslo").

Run the search script:

```bash
./scripts/search-stop.sh "STOP_NAME"
```

**Handle results:**

- **No matches found:** Inform the user that no stops were found. Suggest trying a different search term or being more specific.

- **One match found:** Display the stop name and ID. If the user wants departures, confirm before proceeding. If they only wanted to search, stop here.

- **Multiple matches found:** Display the table of matches. If the user wants departures, ask them to select which stop. If they only wanted to search, stop here.

**Error handling:**

- If the script exits with code 1, read STDERR and explain the error to the user
- If the error indicates network/API issues, suggest trying again later
- If the error is about invalid input, explain what characters are allowed

### Step 3: Get Departures (if requested)

Extract the time window from the user's query. Default to 10 minutes if not specified.

Valid time windows: 1-180 minutes.

Run the departures script with the selected stop ID:

```bash
./scripts/get-departures.sh "NSR:StopPlace:XXXXX" TIME_MINUTES
```

**Handle results:**

- **Departures found:** Present the formatted table to the user.

- **No departures found:** Inform the user that there are no departures in the specified time window. Suggest trying a longer time window.

**Error handling:**

- If the script exits with code 1, read STDERR and explain the error to the user
- If the error indicates network/API issues, suggest trying again later
- If the stop ID is invalid, explain that the stop might not exist or might have been removed

## Examples

**Example 1: Departure Query**

```
User: "Show me trains from Oslo S in the next 20 minutes"

Claude:
[runs ./scripts/search-stop.sh "Oslo S"]

Found: Oslo S (NSR:StopPlace:59872)

[runs ./scripts/get-departures.sh "NSR:StopPlace:59872" 20]

Here are the departures from Oslo S in the next 20 minutes:

TIME     LINE     DESTINATION           PLATFORM     MODE
14:23    L1       Lillestrøm           3            rail
14:30    R10      Eidsvoll             5            rail
14:35    L2       Ski                  2            rail
```

**Example 2: Search Only Query**

```
User: "Search for stops named Oslo"

Claude:
[runs ./scripts/search-stop.sh "Oslo"]

Found these stops:

ID                              NAME                      LOCALITY
NSR:StopPlace:59872            Oslo S                    Oslo
NSR:StopPlace:58366            Oslo Sentralstasjon       Oslo
NSR:StopPlace:58195            Oslo bussterminal         Oslo
```

**Example 3: Ambiguous Stop Name**

```
User: "When is the next bus from Sentrum?"

Claude:
[runs ./scripts/search-stop.sh "Sentrum"]

I found multiple stops matching "Sentrum":

ID                              NAME                      LOCALITY
NSR:StopPlace:58195            Sentrum bussterminal      Oslo
NSR:StopPlace:41314            Sentrum                   Bergen
NSR:StopPlace:42815            Sentrum                   Trondheim

Which stop would you like departures from?
```

## Notes

- Scripts are in `scripts/` directory and must be executable
- Both scripts follow repository shell scripting guidelines
- Default time window is 10 minutes if not specified by user
- Scripts handle errors via exit codes and STDERR
- Always present script output in a readable format to the user
EOF
```

- [ ] **Step 3: Test skill file creation**

```bash
# Verify file was created
ls -la .claude/skills/entur.md

# Check file contents
cat .claude/skills/entur.md | head -20
# Expected: Should see frontmatter and beginning of content
```

- [ ] **Step 4: Commit the skill**

```bash
git add .claude/skills/entur.md
git commit -m "feat: add Entur Claude skill for transport queries

- Orchestrates stop search and departures workflow
- Supports both departure queries and search-only queries
- Handles single/multiple match scenarios
- Provides clear error handling and user feedback"
```

---

## Task 4: Update CLAUDE.md with Skill Usage

**Files:**
- Modify: `CLAUDE.md`

- [ ] **Step 1: Add skill usage section to CLAUDE.md**

Add this section after the "Entur API" section:

```markdown
## Using the Entur Skill

The Entur skill is located in `.claude/skills/entur.md` and provides conversational access to Norwegian public transport data.

**Query Types:**

1. **Departure Queries** - "Show me trains from Oslo S in 20 minutes"
   - Searches for the stop
   - Gets user selection if multiple matches
   - Displays departures in specified time window (default: 10 minutes)

2. **Search Queries** - "Find stops named Bergen"
   - Searches for matching stops
   - Displays results table
   - Stops after showing matches

**Scripts:**

- `scripts/search-stop.sh "stop name"` - Search for stops
- `scripts/get-departures.sh "NSR:StopPlace:XXXXX" MINUTES` - Get departures

Both scripts can be run standalone from the command line for testing.
```

- [ ] **Step 2: Commit CLAUDE.md update**

```bash
git add CLAUDE.md
git commit -m "docs: add Entur skill usage to CLAUDE.md

- Document query types and workflow
- List available scripts and their usage
- Clarify default time window"
```

---

## Final Verification

- [ ] **Step 1: Verify all files exist**

```bash
ls -la scripts/search-stop.sh scripts/get-departures.sh .claude/skills/entur.md
# Expected: All three files should exist and scripts should be executable (rwxr-xr-x)
```

- [ ] **Step 2: Run end-to-end manual test**

```bash
# Test the complete workflow manually

# 1. Search for a stop
./scripts/search-stop.sh "Oslo S"
# Expected: Table with Oslo S stop information

# 2. Get departures using the stop ID from step 1
./scripts/get-departures.sh "NSR:StopPlace:59872" 10
# Expected: Table with upcoming departures

# 3. Test error cases
./scripts/search-stop.sh "Oslo; rm -rf /"
# Expected: Validation error to STDERR

./scripts/get-departures.sh "INVALID" 10
# Expected: Validation error to STDERR
```

- [ ] **Step 3: Create final commit if needed**

```bash
# If any final adjustments were made, commit them
git status
# If there are uncommitted changes, review and commit
```

---

## Completion

All tasks complete. The implementation includes:

1. ✅ `scripts/search-stop.sh` - Stop search with validation, API integration, table formatting
2. ✅ `scripts/get-departures.sh` - Departures with validation, API integration, table formatting
3. ✅ `.claude/skills/entur.md` - Claude skill with full orchestration logic
4. ✅ Updated `CLAUDE.md` with usage documentation

The skill can now be invoked by asking about Norwegian public transport departures or searching for stops.