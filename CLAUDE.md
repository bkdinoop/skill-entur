# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

This is a Claude Code skill for interacting with Entur, Norway's national public transport journey planner and ticketing system.

## Development

### Testing Skills

To test a skill during development:

```bash
# Test the skill in Claude Code by invoking it
# Skills are loaded from .claude/skills/ directory
```

### Skill Structure

Skills follow this format:
- **Frontmatter**: YAML metadata (name, description, trigger conditions)
- **Content**: Instructions for Claude to follow when the skill is invoked

### Shell Scripting Guidelines

**Strict Mode**: Run shell scripts in strict mode:
```bash
set -euo pipefail
```

**Variable Safety**: Consider variable safety and formatting. Use `"${var}"` for variable expansion.

**Functions**: If a script is getting large, use functions and include a `main()` function.

**Input Validation**: Always validate inputs before processing.

**Error Handling**: All error messages should go to STDERR using `>&2`.

**Function Documentation**: All function header comments must describe the API behavior:
```bash
# Description of the function.
# Globals:
#   VAR_NAME - description of global variable used/modified
# Arguments:
#   $1 - description of first argument
# Outputs:
#   Writes progress to STDOUT
#   Writes errors to STDERR
# Returns:
#   0 on success, non-zero on error
```

**Pipeline Formatting**:
- Single line if the entire pipeline fits
- Otherwise, split one pipe segment per line with the pipe on the newline and 2-space indent:
```bash
command1 \
  | command2 \
  | command3
```
- Use `\` for line continuation with `|`, `||`, and `&&`

**Control Flow**:
- Put `; then` and `; do` on the same line as `if`, `for`, or `while`
- Put `else` on its own line
- Put closing statements (`fi`, `done`) on their own line, vertically aligned with the opening statement:
```bash
if [[ condition ]]; then
  action
else
  other_action
fi

for item in list; do
  process "${item}"
done
```

## Entur API

Entur provides public APIs for Norwegian public transport data:
- **Journey Planner API**: Search for routes and departures
- **Geocoder API**: Location search and reverse geocoding
- **National Stop Register (NSR)**: Stop place data

API documentation: https://developer.entur.org/

## Using the Entur Skill

The Entur skill is located in `.claude/skills/entur/SKILL.md` and provides conversational access to Norwegian public transport data.

**Query Types:**

1. **Departure Queries** - "Show me trains from Oslo S in 20 minutes"
   - Searches for the stop
   - Gets user selection if multiple matches
   - Displays departures in specified time window (default: 10 minutes)

2. **Search Queries** - "Find stops named Bergen"
   - Searches for matching stops
   - Displays results table
   - Stops after showing matches

3. **Disruption Queries** - "What are the current disruptions?"
   - Fetches service disruptions across Norway
   - Displays 20 most recent active disruptions
   - No stop search required

4. **Route Planning Queries** - "Plan a route from Oslo S to Bergen"
   - Searches for both origin and destination stops
   - Gets user selection if multiple matches
   - Displays up to 3 route options with legs and transfer details

**Scripts:**

- `.claude/skills/entur/scripts/search-stop.sh "stop name"` - Search for stops
- `.claude/skills/entur/scripts/get-departures.sh "NSR:StopPlace:XXXXX" MINUTES` - Get departures
- `.claude/skills/entur/scripts/plan-route.sh "NSR:StopPlace:XXXXX" "NSR:StopPlace:XXXXX" [HH:MM]` - Plan routes between stops
- `.claude/skills/entur/scripts/get-disruptions.sh` - Check service disruptions

Both scripts can be run standalone from the command line for testing.
