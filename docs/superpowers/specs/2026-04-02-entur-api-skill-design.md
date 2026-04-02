# Entur API Skill Design

**Date:** 2026-04-02
**Author:** Pi (Claude Code)
**Status:** Approved

## Overview

Build a Claude Code skill for querying Norwegian public transport departures via the Entur API. Users provide stop names in natural language, and the system searches for matching stops, lets the user select one, then displays upcoming departures in a formatted table.

## Goals

- Enable users to query Norwegian public transport departures conversationally
- Enable users to search for stops/stations by name
- Use shell scripts as query tools for Entur API integration
- Display results in human-readable table format
- Handle ambiguous stop names gracefully with user selection

## Non-Goals

- Real-time updates or push notifications
- Journey planning (routing between locations)
- Ticketing or booking
- Historical departure data

## Architecture

### Three-Layer System

**1. Shell Scripts (Query Tools)**
- `scripts/search-stop.sh` - searches for stops by name
- `scripts/get-departures.sh` - fetches departures for a stop ID

**2. Claude Skill**
- Located in `.claude/skills/entur.md`
- Orchestrates multi-step flow: search → selection → departures
- Invokes scripts and presents results conversationally

**3. Entur GraphQL API**
- Journey Planner API (departures)
- Geocoder API (stop search)
- Authentication via `ET-Client-Name: skill-entur` header

Scripts are standalone executables - they can be run directly from terminal or invoked by Claude.

## Component Design

### search-stop.sh

**Purpose:** Search for stops by name and return matches.

**Interface:**
```bash
Usage: ./scripts/search-stop.sh "oslo s"
```

**Output Format:**
```
ID                          NAME                    LOCALITY
NSR:StopPlace:59872        Oslo S                  Oslo
NSR:StopPlace:58366        Oslo Sentralstasjon     Oslo
```

**Implementation:**
- Uses `curl` to call Geocoder GraphQL endpoint
- Parses JSON with `jq`
- Formats output with `printf` for table alignment
- Filters results to only stop places (categories: `onstreetBus`, `railStation`)

**API Query:**
```graphql
query {
  geocoder {
    search(text: "SEARCH_TERM") {
      features {
        properties {
          id
          name
          locality
          category
        }
      }
    }
  }
}
```

**Error Handling:**
- API failure (network, timeout): exit code 1, error to STDERR
- No results: exit code 0, empty table
- Invalid input: exit code 1, validation error to STDERR

### get-departures.sh

**Purpose:** Fetch departures for a specific stop within a time window.

**Interface:**
```bash
Usage: ./scripts/get-departures.sh "NSR:StopPlace:59872" 10
```

Arguments:
- `$1` - Stop place ID (NSR format)
- `$2` - Time window in minutes

**Output Format:**
```
TIME    LINE    DESTINATION         PLATFORM    MODE
14:23   L1      Lillestrøm          3           rail
14:30   R10     Eidsvoll            5           rail
14:35   L2      Ski                 2           rail
```

**Implementation:**
- Uses `curl` to call Journey Planner GraphQL endpoint
- Parses JSON with `jq`
- Converts ISO timestamps to local time (HH:MM)
- Formats output with `printf` for table alignment

**API Query:**
```graphql
query {
  stopPlace(id: "STOP_ID") {
    estimatedCalls(timeRange: TIME_SECONDS, numberOfDepartures: 20) {
      expectedDepartureTime
      destinationDisplay { frontText }
      serviceJourney {
        line { publicCode }
        transportMode
      }
      quay { publicCode }
    }
  }
}
```

Note: `timeRange` is in seconds (10 minutes = 600 seconds).

**Error Handling:**
- API failure: exit code 1, error to STDERR
- No departures in time window: exit code 0, empty table
- Invalid stop ID: exit code 1, validation error to STDERR

### Claude Skill

**File:** `.claude/skills/entur.md`

**Trigger Conditions:**
- User asks about departures, trains, buses from Norwegian locations
- User wants to search for a stop or station
- Keywords: "departures", "when is the next", "trains from", "buses from", "search stop", "search station", "find stop", "find station"
- Norwegian place names present in query

**Execution Flow:**

1. **Extract stop name** from user query (e.g., "Oslo S", "Bergen stasjon")
2. **Run search-stop.sh** with the stop name
3. **Handle matches:**
   - One match: Confirm with user before proceeding (if getting departures)
   - Multiple matches: Show table, ask user to select (if getting departures) or just display results (if only searching)
   - No matches: Inform user, suggest trying different search term
4. **If user wants departures:**
   - Extract time window from query (default: 10 minutes if not specified)
   - Run get-departures.sh with selected stop ID and time window
   - Present departures table to user
5. **If user only wants to search:** Stop after showing search results

**Error Handling:**
- Script exit code != 0: Read STDERR, explain error to user
- API unreachable: Suggest trying again later
- Scripts missing: Inform user that query tools need installation

**Example Interaction:**

*Departures query:*
```
User: "Show me trains from Oslo S in the next 20 minutes"

Claude:
[runs search-stop.sh "Oslo S"]
Found: Oslo S (NSR:StopPlace:59872)

[runs get-departures.sh "NSR:StopPlace:59872" 20]

Here are the departures from Oslo S in the next 20 minutes:

TIME    LINE    DESTINATION         PLATFORM    MODE
14:23   L1      Lillestrøm          3           rail
14:30   R10     Eidsvoll            5           rail
14:35   L2      Ski                 2           rail
```

*Search only query:*
```
User: "Search for stops named Oslo"

Claude:
[runs search-stop.sh "Oslo"]

Found these stops:

ID                          NAME                    LOCALITY
NSR:StopPlace:59872        Oslo S                  Oslo
NSR:StopPlace:58366        Oslo Sentralstasjon     Oslo
NSR:StopPlace:58195        Oslo bussterminal       Oslo
```

## Input Validation & Security

### search-stop.sh

**Stop Name Validation:**
- Length: 1-200 characters
- Allowed characters: `a-zA-Z0-9æøåÆØÅ \'-,.`
- Blocked characters: `$ ; | & < > ( ) { } [ ] \ \` * ? ! ~ #`
- Regex: `^[a-zA-Z0-9æøåÆØÅ\ \'\-\,\.]{1,200}$`

**Rationale:** Supports Norwegian characters and practical address formats (e.g., "Storgata 1, Oslo") while preventing shell injection.

### get-departures.sh

**Stop ID Validation:**
- Pattern: `NSR:StopPlace:[0-9]+`
- Example: `NSR:StopPlace:59872`

**Time Window Validation:**
- Type: Positive integer
- Range: 1-180 minutes
- Reject non-integer or out-of-range values

## API Integration

### Endpoints

**Geocoder API:**
```
POST https://api.entur.io/geocoder/v1/graphql
Content-Type: application/json
ET-Client-Name: skill-entur
```

**Journey Planner API:**
```
POST https://api.entur.io/journey-planner/v3/graphql
Content-Type: application/json
ET-Client-Name: skill-entur
```

### Authentication

Both APIs require the `ET-Client-Name` header set to `skill-entur`. This identifies the application to Entur.

Reference: https://developer.entur.org/pages-intro-authentication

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

**Control Flow:**
- `; then` and `; do` on same line as `if`/`for`/`while`
- `else` on its own line
- Closing statements (`fi`, `done`) vertically aligned with opening

## Testing Strategy

### Script Testing

**search-stop.sh:**
```bash
# Valid well-known stop
./scripts/search-stop.sh "oslo s"

# Ambiguous name (multiple matches)
./scripts/search-stop.sh "oslo"

# Invalid/unknown location
./scripts/search-stop.sh "nonexistent place xyz"

# Norwegian characters
./scripts/search-stop.sh "Trøndelag"
./scripts/search-stop.sh "Ålesund"

# Address format with numbers
./scripts/search-stop.sh "Storgata 1, Oslo"

# Invalid characters (should fail)
./scripts/search-stop.sh "Oslo; rm -rf /"
```

**get-departures.sh:**
```bash
# Valid stop with departures
./scripts/get-departures.sh "NSR:StopPlace:59872" 10

# Valid stop, longer window
./scripts/get-departures.sh "NSR:StopPlace:59872" 30

# Valid stop, no departures (late night)
./scripts/get-departures.sh "NSR:StopPlace:59872" 10

# Invalid stop ID (should fail)
./scripts/get-departures.sh "INVALID_ID" 10

# Invalid time - non-integer (should fail)
./scripts/get-departures.sh "NSR:StopPlace:59872" "abc"

# Invalid time - out of range (should fail)
./scripts/get-departures.sh "NSR:StopPlace:59872" 200
```

### Skill Integration Testing

**Test Cases:**
1. User query with clear stop name → single match flow
2. User query with ambiguous name → selection flow
3. User query with explicit time → uses specified minutes
4. User query without time → uses 10 minute default
5. User search-only query → displays results without proceeding to departures
6. Network failure → graceful error handling

### Success Criteria

- Scripts follow shell guidelines (verified by shellcheck)
- Table output is aligned and readable
- Times display in HH:MM format
- Norwegian characters render correctly
- Input validation blocks injection attempts
- Error messages are clear and actionable

## Dependencies

**Required System Tools:**
- `bash` (v4.0+)
- `curl` (for HTTP requests)
- `jq` (for JSON parsing)

These are standard on macOS and most Linux distributions.

## File Structure

```
skill-entur/
├── .claude/
│   └── skills/
│       └── entur.md              # Skill definition
├── scripts/
│   ├── search-stop.sh            # Stop search executable
│   └── get-departures.sh         # Departures executable
├── docs/
│   └── superpowers/
│       └── specs/
│           └── 2026-04-02-entur-api-skill-design.md
├── CLAUDE.md                     # Repository guide
└── LICENSE
```

Scripts must be executable: `chmod +x scripts/*.sh`

## Future Enhancements (Out of Scope)

- Real-time arrival updates
- Journey planning between two stops
- Filter by transport mode (train only, bus only)
- Save favorite stops
- Multi-language support (currently Norwegian/English)

## References

- Entur Developer Portal: https://developer.entur.org/
- Entur Journey Planner API: https://developer.entur.org/pages-journeyplanner-journeyplanner
- Entur Geocoder API: https://developer.entur.org/pages-geocoder-intro
- Authentication: https://developer.entur.org/pages-intro-authentication
