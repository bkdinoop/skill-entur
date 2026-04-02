# Entur Route Planner Feature Design

**Date:** 2026-04-02
**Author:** Pi (Claude Code)
**Status:** Approved

## Overview

Add route planning functionality to the existing Entur skill. Users can plan trips between two stops by providing origin and destination names. The system searches for both stops, handles multiple matches, then calls the Journey Planner API to return the top 3 route options with detailed legs showing each segment of the journey.

## Goals

- Enable users to plan trips between two stops in Norwegian public transport
- Display top 3 route options with detailed journey legs
- Reuse existing search-stop.sh for origin and destination resolution
- Show departure time, arrival time, duration, and number of transfers for each route
- Display detailed legs (each train/bus/tram/metro segment) for each route
- Support both "depart now" and "depart at specific time" scenarios

## Non-Goals

- Multi-stop journeys (more than 2 stops)
- Return trips or round-trip planning
- Price information
- Real-time seat availability
- Accessibility requirements
- Alternative transport modes (walking, biking, car)
- Route preferences (fastest, least transfers, etc.)

## Architecture

### Extension to Existing System

Add a fourth component to the existing architecture:

**New Component:**
- `plan-route.sh` - Plans routes between two stops via Journey Planner API

**Updated Component:**
- `.claude/skills/entur/SKILL.md` - Add route planning as fourth query type

**Reused Components:**
- `search-stop.sh` - Used twice (origin and destination searches)

**Existing Components (unchanged):**
- `get-departures.sh` - Departures functionality
- `get-disruptions.sh` - Disruptions functionality

The new script follows the same pattern: standalone executable that can be run from terminal or invoked by the Claude skill.

## Component Design

### plan-route.sh

**Purpose:** Plan routes between two stops and display journey options.

**Interface:**
```bash
Usage: ./plan-route.sh "NSR:StopPlace:59872" "NSR:StopPlace:62339" ["15:30"]
```

Arguments:
- `$1` - Origin stop ID (NSR format)
- `$2` - Destination stop ID (NSR format)
- `$3` - Departure time HH:MM format (optional, defaults to now)

**Output Format:**
```
Route 1:
  Depart: 15:30  |  Arrive: 15:52  |  Duration: 22m  |  Transfers: 0

  15:30 - 15:52  |  R10 (rail)  |  Oslo S → Lillestrøm

Route 2:
  Depart: 15:45  |  Arrive: 16:10  |  Duration: 25m  |  Transfers: 1

  15:45 - 16:00  |  L1 (rail)   |  Oslo S → Romerike
  16:05 - 16:10  |  Bus 100     |  Romerike → Lillestrøm

Route 3:
  Depart: 16:00  |  Arrive: 16:25  |  Duration: 25m  |  Transfers: 1

  16:00 - 16:15  |  R11 (rail)  |  Oslo S → Strømmen
  16:20 - 16:25  |  Bus 200     |  Strømmen → Lillestrøm
```

**Implementation:**
- Uses `curl` to call Journey Planner GraphQL endpoint
- Parses JSON with `jq`
- Converts ISO timestamps to HH:MM format
- Calculates duration from seconds to "Xh Ym" format
- Calculates transfers as `legs.length - 1`
- Formats output with clear route sections and leg details

**API Query:**
```graphql
query {
  trip(
    from: {place: "NSR:StopPlace:59872"}
    to: {place: "NSR:StopPlace:62339"}
    dateTime: "2026-04-02T15:30:00+02:00"
    numTripPatterns: 3
  ) {
    tripPatterns {
      startTime
      endTime
      duration
      legs {
        mode
        fromPlace { name }
        toPlace { name }
        line { publicCode }
        aimedStartTime
        aimedEndTime
      }
    }
  }
}
```

**Input Validation:**
- Origin stop ID: Pattern `NSR:StopPlace:[0-9]+`
- Destination stop ID: Pattern `NSR:StopPlace:[0-9]+`
- Departure time (if provided): Pattern `[0-9]{2}:[0-9]{2}` (HH:MM format)
- Validate origin != destination

**Error Handling:**
- API failure: exit code 1, error to STDERR
- No routes found: exit code 0, message "No routes found between [origin] and [destination]"
- Invalid stop IDs: exit code 1, validation error to STDERR
- Invalid time format: exit code 1, validation error to STDERR
- Same origin and destination: exit code 1, error to STDERR

### Claude Skill Updates

**File:** `.claude/skills/entur/SKILL.md`

**Updated Frontmatter:**
```yaml
description: Query Norwegian public transport departures, search for stops, check service disruptions, and plan routes using Entur API. Use when user asks about trains, buses, departures from Norwegian locations, wants to search for stops/stations, check for disruptions/delays, or plan trips between stops.
```

**New Trigger Keywords:**
- "plan trip", "route from", "how do I get to", "travel from", "journey from", "plan journey", "trip planner"
- Must mention both origin and destination (e.g., "from X to Y")

**Execution Flow Addition:**

Update "Step 1: Understand User Intent" to include fourth option:
```markdown
4. **Route Planning** - plan a trip between two stops
```

Add new "Step 5: Plan Route" section with orchestration steps:
1. Extract origin stop name from query
2. Run search-stop.sh with origin name
3. Handle matches - get user selection if needed
4. Extract destination stop name from query
5. Run search-stop.sh with destination name
6. Handle matches - get user selection if needed
7. Extract departure time from query (optional, default to "now")
8. Validate time format if provided (HH:MM)
9. Run plan-route.sh with origin ID, destination ID, and optional time
10. Present the 3 route options with detailed legs

**Error Handling:**
- Script exit code 1: Read STDERR, explain error, suggest retry
- If origin == destination: Inform user and suggest different destination

**New Example:**

```
User: "Plan a trip from Oslo S to Lillestrøm at 15:30"

Claude:
[runs search-stop.sh "Oslo S"]
Origin: Oslo S (NSR:StopPlace:59872)

[runs search-stop.sh "Lillestrøm"]
Destination: Lillestrøm stasjon (NSR:StopPlace:62339)

[runs plan-route.sh "NSR:StopPlace:59872" "NSR:StopPlace:62339" "15:30"]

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

## Testing Strategy

### Script Testing

**plan-route.sh:**
```bash
# Test with Oslo S to Lillestrøm, depart now
./plan-route.sh "NSR:StopPlace:59872" "NSR:StopPlace:62339"
# Expected: 3 routes with detailed legs

# Test with specific departure time
./plan-route.sh "NSR:StopPlace:59872" "NSR:StopPlace:62339" "15:30"
# Expected: 3 routes departing around 15:30

# Test with same origin and destination (should fail)
./plan-route.sh "NSR:StopPlace:59872" "NSR:StopPlace:59872"
# Expected: Error message to STDERR, exit code 1

# Test with invalid stop ID format (should fail)
./plan-route.sh "INVALID_ID" "NSR:StopPlace:62339"
# Expected: Error message to STDERR, exit code 1

# Test with invalid time format (should fail)
./plan-route.sh "NSR:StopPlace:59872" "NSR:StopPlace:62339" "25:99"
# Expected: Error message to STDERR, exit code 1

# Test with no route available (very remote locations)
# Expected: "No routes found" message, exit code 0
```

**Success Criteria:**
- Script follows shell guidelines (verified by shellcheck)
- Output clearly shows route hierarchy (route summary, then legs)
- Times display in HH:MM format
- Duration displays as human-readable (Xh Ym)
- Transfers count is accurate (legs - 1)
- Error messages are clear and actionable

### Skill Integration Testing

**Test Cases:**
1. User query with clear origin and destination → single match for both → displays routes
2. User query with ambiguous origin → shows matches, gets selection → proceeds
3. User query with specific departure time → uses specified time
4. User query without departure time → uses current time ("now")
5. User query with same origin and destination → error handling
6. Network failure → graceful error handling

## Input Validation & Security

**plan-route.sh:**

**Origin Stop ID Validation:**
- Pattern: `NSR:StopPlace:[0-9]+`
- Example: `NSR:StopPlace:59872`

**Destination Stop ID Validation:**
- Pattern: `NSR:StopPlace:[0-9]+`
- Example: `NSR:StopPlace:62339`

**Same Stop Check:**
- If origin == destination, exit with error

**Departure Time Validation (optional parameter):**
- Pattern: `[0-9]{2}:[0-9]{2}` (HH:MM)
- Range: HH must be 00-23, MM must be 00-59
- If not provided, use current time

**Security Considerations:**
- Stop IDs are validated with strict regex (no injection risk)
- Time format is validated (no injection risk)
- GraphQL query uses validated inputs only

## API Integration

### Endpoint

**Journey Planner API:**
```
POST https://api.entur.io/journey-planner/v3/graphql
Content-Type: application/json
ET-Client-Name: skill-entur
```

### GraphQL Query Structure

```graphql
query {
  trip(
    from: {place: "ORIGIN_ID"}
    to: {place: "DESTINATION_ID"}
    dateTime: "YYYY-MM-DDTHH:MM:SS+02:00"  # Optional, omit for "now"
    numTripPatterns: 3
  ) {
    tripPatterns {
      startTime
      endTime
      duration
      legs {
        mode
        fromPlace { name }
        toPlace { name }
        line { publicCode }
        aimedStartTime
        aimedEndTime
      }
    }
  }
}
```

### Response Structure

```json
{
  "data": {
    "trip": {
      "tripPatterns": [
        {
          "startTime": "2026-04-02T15:30:00+02:00",
          "endTime": "2026-04-02T15:52:00+02:00",
          "duration": 1320,
          "legs": [
            {
              "mode": "rail",
              "fromPlace": {"name": "Oslo S"},
              "toPlace": {"name": "Lillestrøm stasjon"},
              "line": {"publicCode": "R10"},
              "aimedStartTime": "2026-04-02T15:30:00+02:00",
              "aimedEndTime": "2026-04-02T15:52:00+02:00"
            }
          ]
        }
      ]
    }
  }
}
```

## Shell Scripting Standards

All scripts follow the repository's shell scripting guidelines:

**Strict Mode:**
```bash
#!/usr/bin/env bash
set -euo pipefail
```

**Function Documentation:**
```bash
# Description of the function.
# Globals:
#   VAR_NAME - description
# Arguments:
#   $1 - description
# Outputs:
#   Writes to STDOUT/STDERR
# Returns:
#   0 on success, non-zero on error
```

**Error Handling:**
- All errors go to STDERR via `>&2`
- Use meaningful error messages
- Exit with appropriate codes

**Variable Safety:**
- Use `"${var}"` for variable expansion
- Validate all inputs before use

## Dependencies

**Required System Tools:**
- `bash` (v4.0+)
- `curl` (for HTTP requests)
- `jq` (for JSON parsing)
- `date` (for time conversion)

These are standard on macOS and most Linux distributions.

## File Structure

```
skill-entur/
├── .claude/
│   └── skills/
│       └── entur/
│           ├── SKILL.md              # Updated with route planning query type
│           └── scripts/
│               ├── search-stop.sh    # Existing - reused
│               ├── get-departures.sh # Existing
│               ├── get-disruptions.sh # Existing
│               └── plan-route.sh     # NEW
├── docs/
│   └── superpowers/
│       └── specs/
│           ├── 2026-04-02-entur-api-skill-design.md
│           ├── 2026-04-02-entur-disruptions-design.md
│           └── 2026-04-02-entur-route-planner-design.md # NEW
├── CLAUDE.md
└── LICENSE
```

## Future Enhancements (Out of Scope)

- Multi-stop journeys
- Route filtering by preferences (fastest, least transfers, least walking)
- Alternative route suggestions (avoid specific lines/modes)
- Real-time updates showing delays affecting the planned route
- Save favorite routes
- Return trip planning

## References

- Entur Journey Planner API: https://developer.entur.org/pages-journeyplanner-journeyplanner
- Entur Developer Portal: https://developer.entur.org/
