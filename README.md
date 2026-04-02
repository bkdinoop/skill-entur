# Entur - Norwegian Public Transport Skill

A Claude Code skill for querying Norwegian public transport information using the Entur API.

## Features

Query Norwegian public transport directly from Claude Code with natural language:

- 🚉 **Departures** - Check upcoming departures from any stop
- 🔍 **Stop Search** - Find stops and stations by name
- ⚠️ **Service Disruptions** - View current disruptions across Norway
- 🗺️ **Route Planning** - Plan trips between two locations with detailed journey legs

## Quick Start

The skill automatically activates when you ask about Norwegian public transport. Just ask naturally:

```
"Show me trains from Oslo S"
"Are there any disruptions?"
"How do I get from Majorstuen to Fornebu?"
"Find stops named Bergen"
```

## Usage Examples

### Check Departures

```
You: Show me departures from Oslo S in the next 20 minutes

Claude will:
- Search for "Oslo S"
- Display upcoming departures with times, lines, destinations, and platforms
```

### Plan a Route

```
You: How do I get from Helsfyr to Sognsvann?

Claude will:
- Search for both stops
- Display top 3 route options with detailed legs
- Show departure/arrival times, duration, and number of transfers
```

### Check Service Disruptions

```
You: Are there any disruptions right now?

Claude will:
- Fetch current active disruptions
- Display 20 most recent issues affecting Norwegian transport
```

### Search for Stops

```
You: Search for stops named Lillestrøm

Claude will:
- Display all matching stops with their IDs and locations
```

## Architecture

The skill uses a modular architecture with standalone shell scripts:

```
.claude/skills/entur/
├── SKILL.md                    # Skill definition and orchestration logic
└── scripts/
    ├── search-stop.sh          # Search for stops by name
    ├── get-departures.sh       # Fetch departures from a stop
    ├── get-disruptions.sh      # Fetch service disruptions
    └── plan-route.sh           # Plan routes between two stops
```

### Query Tools (Scripts)

Each script can be run standalone from the command line:

```bash
# Search for stops
./.claude/skills/entur/scripts/search-stop.sh "Oslo S"

# Get departures (stop ID, minutes)
./.claude/skills/entur/scripts/get-departures.sh "NSR:StopPlace:59872" 10

# Check disruptions
./.claude/skills/entur/scripts/get-disruptions.sh

# Plan route (origin ID, destination ID, optional HH:MM time)
./.claude/skills/entur/scripts/plan-route.sh "NSR:StopPlace:59872" "NSR:StopPlace:62339" "15:30"
```

## API Integration

The skill integrates with three Entur APIs:

1. **Geocoder API v2** - Stop search via REST
   - Endpoint: `https://api.entur.io/geocoder/v2/autocomplete`
   - Returns: GeoJSON FeatureCollection with stop details

2. **Journey Planner API v3** - Departures and routes via GraphQL
   - Endpoint: `https://api.entur.io/journey-planner/v3/graphql`
   - Returns: Trip patterns, departure times, route legs

3. **SIRI-SX API v1** - Service disruptions via REST
   - Endpoint: `https://api.entur.io/realtime/v1/rest/sx`
   - Returns: XML with situation exchange data

All requests include the `ET-Client-Name: skill-entur` header as required by Entur.

## Requirements

- **bash** (v4.0+)
- **curl** - HTTP requests
- **jq** - JSON parsing
- **xmllint** - XML parsing (included with macOS)
- **date** - Time conversion

These tools are standard on macOS and most Linux distributions.

## Development

### Shell Scripting Guidelines

All scripts follow strict conventions:

- **Strict mode**: `set -euo pipefail`
- **Function documentation**: Globals, Arguments, Outputs, Returns
- **Input validation**: Prevent injection, validate formats
- **Error handling**: All errors to STDERR, meaningful exit codes
- **Variable safety**: Always use `"${var}"` expansion

See `CLAUDE.md` for complete guidelines.

### Testing Scripts

Scripts can be tested independently:

```bash
# Test stop search with Norwegian characters
./.claude/skills/entur/scripts/search-stop.sh "Trøndelag"

# Test departures at Oslo S
./.claude/skills/entur/scripts/get-departures.sh "NSR:StopPlace:59872" 15

# Test disruptions
./.claude/skills/entur/scripts/get-disruptions.sh

# Test route planning
./.claude/skills/entur/scripts/plan-route.sh "NSR:StopPlace:59872" "NSR:StopPlace:62339"
```

### Input Validation

Scripts validate all inputs to prevent security issues:

- **Stop names**: 1-200 chars, Norwegian characters (æøåÆØÅ), alphanumeric, spaces, basic punctuation
- **Stop IDs**: Must match `NSR:StopPlace:[0-9]+`
- **Time windows**: 1-180 minutes (integer)
- **Departure times**: HH:MM format (00:00 to 23:59)

## Documentation

- **CLAUDE.md** - Repository guide with development rules and skill usage
- **docs/superpowers/specs/** - Design specifications for each feature
- **docs/superpowers/plans/** - Implementation plans for each feature

## License

MIT License - see [LICENSE](LICENSE) file for details.

## References

- [Entur Developer Portal](https://developer.entur.org/)
- [Journey Planner API](https://developer.entur.org/pages-journeyplanner-journeyplanner)
- [Geocoder API](https://developer.entur.org/pages-geocoder-intro/)
- [Real-Time Data API](https://developer.entur.org/pages-real-time-intro/)

---

Built with ❤️ for Norwegian public transport users
