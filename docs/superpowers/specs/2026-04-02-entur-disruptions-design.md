# Entur Disruptions Feature Design

**Date:** 2026-04-02
**Author:** Pi (Claude Code)
**Status:** Approved

## Overview

Add disruption checking functionality to the existing Entur skill. Users can query for current service disruptions across Norwegian public transport with a simple command. The system fetches the 20 most recent active disruptions and displays them in a table format.

## Goals

- Enable users to check current disruptions in Norwegian public transport
- Display the 20 most recent active disruptions
- Use consistent table format with existing scripts
- Integrate seamlessly with existing Entur skill

## Non-Goals

- Historical disruption data
- Disruptions for specific stops or lines only
- Disruption filtering by severity or type
- Push notifications or alerts
- Disruption predictions

## Architecture

### Extension to Existing System

Add a third component to the existing three-layer architecture:

**New Component:**
- `get-disruptions.sh` - Fetches and formats current disruptions from SIRI-SX API

**Updated Component:**
- `.claude/skills/entur/SKILL.md` - Add disruption checking as third query type

**Existing Components (unchanged):**
- `search-stop.sh` - Stop search functionality
- `get-departures.sh` - Departures functionality

The new script follows the same pattern: standalone executable that can be run from terminal or invoked by the Claude skill.

## Component Design

### get-disruptions.sh

**Purpose:** Fetch and display current service disruptions across Norwegian public transport.

**Interface:**
```bash
Usage: ./get-disruptions.sh
```

Takes no arguments.

**Output Format:**
```
LINE/ROUTE              DESCRIPTION
L1, L2, L3             Track work at Oslo S - expect delays
R10                    Signaling issues between Lillestrøm and Eidsvoll
Bus 31                 Route diverted due to road closure on Karl Johans gate
```

**Implementation:**
- Uses `curl` to call SIRI-SX REST endpoint
- Parses XML response with `xmllint --xpath` (available on macOS by default)
- Extracts disruption data from `<PtSituationElement>` nodes
- Filters to currently active disruptions (ValidityPeriod includes current time)
- Limits to 20 most recent (sorted by `<CreationTime>` descending)
- Formats output with `printf` for table alignment

**API Endpoint:**
```
GET https://api.entur.io/realtime/v1/rest/sx
Headers:
  ET-Client-Name: skill-entur
Response: XML (SIRI 2.0 format)
```

**XML Structure to Parse:**
```xml
<PtSituationElement>
  <CreationTime>2026-04-02T10:00:00</CreationTime>
  <Summary>Brief description</Summary>
  <Description>Detailed description</Description>
  <ValidityPeriod>
    <StartTime>2026-04-02T10:00:00</StartTime>
    <EndTime>2026-04-02T18:00:00</EndTime>
  </ValidityPeriod>
  <Affects>
    <VehicleJourneys>
      <AffectedVehicleJourney>
        <LineRef>RUT:Line:1</LineRef>
      </AffectedVehicleJourney>
    </VehicleJourneys>
  </Affects>
</PtSituationElement>
```

**Extraction Logic:**
1. Parse all `<PtSituationElement>` nodes
2. For each disruption, extract:
   - Description: Use `<Summary>` if available, otherwise `<Description>`, truncate to 80 chars
   - Affected lines: Extract all `<LineRef>` values, parse line number/name from ID
   - Validity: Check if current time is within `<StartTime>` to `<EndTime>`
3. Filter: Only include active disruptions (validity period covers now)
4. Sort: By `<CreationTime>` descending
5. Limit: Take first 20

**Error Handling:**
- API failure (network, timeout): exit code 1, error to STDERR
- Empty response: exit code 0, message "No current disruptions"
- Invalid XML: exit code 1, error to STDERR
- XML parsing tools unavailable: exit code 1, error to STDERR

### Claude Skill Updates

**File:** `.claude/skills/entur/SKILL.md`

**Updated Frontmatter:**
```yaml
description: Query Norwegian public transport departures, search for stops, and check service disruptions using Entur API. Use when user asks about trains, buses, departures from Norwegian locations, wants to search for stops/stations, or check for disruptions/delays.
```

**New Trigger Keywords:**
- "disruptions", "delays", "issues", "problems", "service status", "cancellations"

**Execution Flow Addition:**

Add new Step 1a: Detect if user wants disruptions.

If disruption query detected:
1. Run `get-disruptions.sh`
2. Present results:
   - If disruptions found: Display the table
   - If no disruptions: "No current disruptions in Norwegian public transport"
3. Error handling: If script fails, explain error and suggest trying again

If not disruption query, proceed with existing flow (search stops, get departures).

**New Example:**

```
User: "Are there any disruptions right now?"

Claude:
[runs ./.claude/skills/entur/scripts/get-disruptions.sh]

Current disruptions in Norwegian public transport:

LINE/ROUTE              DESCRIPTION
L1, L2, L3             Track work at Oslo S - expect delays
R10                    Signaling issues between Lillestrøm and Eidsvoll
Bus 31                 Route diverted due to road closure
```

Does this skill update design look good?

## Testing Strategy

### Script Testing

**get-disruptions.sh:**
```bash
# Test basic functionality
./get-disruptions.sh
# Expected: Table with current disruptions or "No current disruptions"

# Test during known disruption period
# Expected: Table with active disruptions

# Test error handling (disconnect network if possible)
# Expected: Error message to STDERR, exit code 1
```

**Success Criteria:**
- Script follows shell guidelines (verified by shellcheck)
- Table output is aligned and readable
- XML parsing handles all disruption formats
- Currently active disruptions correctly filtered
- Limit to 20 most recent works
- Error messages are clear and actionable

### Skill Integration Testing

**Test Cases:**
1. User asks "What are the current disruptions?" → runs script, displays results
2. User asks "Are there any delays?" → runs script, displays results
3. User asks for disruptions and departures together → runs both scripts
4. Network failure → graceful error handling

## Input Validation & Security

**get-disruptions.sh:**

No user input required (takes no arguments), so no input validation needed.

**Security considerations:**
- XML parsing must handle malformed responses safely
- Use `xmllint` with proper error handling to prevent XML injection
- Limit response size processing to prevent memory issues (only parse first 20 disruptions)

## API Integration

### Endpoint

**SIRI-SX API:**
```
GET https://api.entur.io/realtime/v1/rest/sx
ET-Client-Name: skill-entur
```

Response: XML (SIRI 2.0 format)

### XML Structure

Key elements to extract:
- `<PtSituationElement>` - Each disruption
- `<CreationTime>` - For sorting
- `<Summary>` or `<Description>` - Disruption text
- `<Affects><VehicleJourneys><LineRef>` - Affected lines
- `<ValidityPeriod><StartTime>` and `<EndTime>` - Active period

## Dependencies

**Required System Tools:**
- `bash` (v4.0+)
- `curl` (for HTTP requests)
- `xmllint` (for XML parsing, included with macOS)
- `date` (for time comparison)

## File Structure

```
skill-entur/
├── .claude/
│   └── skills/
│       └── entur/
│           ├── SKILL.md              # Updated with disruption query type
│           └── scripts/
│               ├── search-stop.sh    # Existing
│               ├── get-departures.sh # Existing
│               └── get-disruptions.sh # NEW
├── docs/
│   └── superpowers/
│       └── specs/
│           ├── 2026-04-02-entur-api-skill-design.md
│           └── 2026-04-02-entur-disruptions-design.md # NEW
├── CLAUDE.md
└── LICENSE
```

## Future Enhancements (Out of Scope)

- Filter disruptions by stop, line, or region
- Show disruption severity levels
- Display estimated duration or resolution time
- Subscribe to disruption alerts
- Historical disruption data

## References

- Entur Real-Time Data API: https://developer.entur.org/pages-real-time-intro/
- SIRI-SX Standard: https://transmodel-cen.eu/index.php/siri/
- Entur Profile Examples: https://github.com/entur/profile-examples
