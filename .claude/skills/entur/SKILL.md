---
name: entur
description: Query Norwegian public transport departures, search for stops, plan routes, and check service disruptions using Entur API. Use when user asks about trains, buses, departures from Norwegian locations, wants to search for stops/stations, plan routes between destinations, or check for disruptions/delays.
---

# Entur - Norwegian Public Transport

Query departures and search stops in Norway's public transport network.

## When to Use

Invoke this skill when:
- User asks about departures, trains, buses from Norwegian locations
- User wants to search for a stop or station by name
- Keywords: "departures", "when is the next", "trains from", "buses from", "search stop", "search station", "find stop", "find station"
- Norwegian place names are mentioned (Oslo, Bergen, Trondheim, etc.)
- User wants to check for service disruptions or delays
- Keywords: "disruptions", "delays", "issues", "problems", "service status", "cancellations"
- User wants to plan a route between two locations
- Keywords: "route", "how do I get from", "directions", "journey", "plan a trip", "navigate from"

## Execution Flow

This skill orchestrates a multi-step process using shell scripts.

### Step 1: Understand User Intent

Determine if the user wants:
1. **Departures** - show upcoming departures from a stop
2. **Search only** - just find and display matching stops
3. **Disruptions** - show current service disruptions across Norway
4. **Route Planning** - plan a route between two locations

If disruptions requested, skip to Step 4 (Get Disruptions).
If route planning requested, skip to Step 5 (Plan Route).
Otherwise, proceed to Step 2 (Search for Stop).

### Step 2: Search for Stop

Extract the stop name from the user's query (e.g., "Oslo S", "Bergen stasjon", "Storgata 1, Oslo").

Run the search script:

```bash
./.claude/skills/entur/scripts/search-stop.sh "STOP_NAME"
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
./.claude/skills/entur/scripts/get-departures.sh "NSR:StopPlace:XXXXX" TIME_MINUTES
```

**Handle results:**

- **Departures found:** Present the formatted table to the user.

- **No departures found:** Inform the user that there are no departures in the specified time window. Suggest trying a longer time window.

**Error handling:**

- If the script exits with code 1, read STDERR and explain the error to the user
- If the error indicates network/API issues, suggest trying again later
- If the stop ID is invalid, explain that the stop might not exist or might have been removed

### Step 4: Get Disruptions (if requested)

Run the disruptions script:

```bash
./.claude/skills/entur/scripts/get-disruptions.sh
```

**Handle results:**

- **Disruptions found:** Present the formatted table to the user.

- **No disruptions found:** Inform the user: "No current disruptions in Norwegian public transport."

**Error handling:**

- If the script exits with code 1, read STDERR and explain the error to the user
- If the error indicates network/API issues, suggest trying again later

### Step 5: Plan Route (if requested)

Extract the origin and destination from the user's query.

Run the route planning script:

```bash
./.claude/skills/entur/scripts/plan-route.sh "ORIGIN" "DESTINATION"
```

**Handle results:**

- **Route(s) found:** Present the formatted journey leg(s) to the user, showing steps, stops, times, and line information.

- **No route found:** Inform the user that no route is available. Suggest checking the stop names or trying alternative locations.

**Error handling:**

- If the script exits with code 1, read STDERR and explain the error to the user
- If the error indicates network/API issues, suggest trying again later
- If the error is about invalid input, explain that both origin and destination are required and should be valid stop names

## Examples

**Example 1: Departure Query**

```
User: "Show me trains from Oslo S in the next 20 minutes"

Claude:
[runs ./.claude/skills/entur/scripts/search-stop.sh "Oslo S"]

Found: Oslo S (NSR:StopPlace:59872)

[runs ./.claude/skills/entur/scripts/get-departures.sh "NSR:StopPlace:59872" 20]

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
[runs ./.claude/skills/entur/scripts/search-stop.sh "Oslo"]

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
[runs ./.claude/skills/entur/scripts/search-stop.sh "Sentrum"]

I found multiple stops matching "Sentrum":

ID                              NAME                      LOCALITY
NSR:StopPlace:58195            Sentrum bussterminal      Oslo
NSR:StopPlace:41314            Sentrum                   Bergen
NSR:StopPlace:42815            Sentrum                   Trondheim

Which stop would you like departures from?
```

**Example 4: Disruption Query**

```
User: "Are there any disruptions right now?"

Claude:
[runs ./.claude/skills/entur/scripts/get-disruptions.sh]

Current disruptions in Norwegian public transport:

LINE/ROUTE              DESCRIPTION
L1, L2, L3             Track work at Oslo S - expect delays
R10                    Signaling issues between Lillestrøm and Eidsvoll
Bus 31                 Route diverted due to road closure on Karl Johans gate
```

**Example 5: Route Planning Query**

```
User: "How do I get from Oslo S to Bergen?"

Claude:
[runs ./.claude/skills/entur/scripts/plan-route.sh "Oslo S" "Bergen"]

Here's a route from Oslo S to Bergen:

LEG 1: Walk
From: Oslo S
To: Oslo Central Station
Duration: 2 min

LEG 2: Train
From: Oslo S (Platform 2)
To: Bergen (Platform 1)
Line: L1
Departure: 14:30
Arrival: 22:15
Duration: 7h 45m
```

## Notes

- Scripts are in `.claude/skills/entur/scripts/` directory and must be executable (search-stop.sh, get-departures.sh, get-disruptions.sh, plan-route.sh)
- All scripts follow repository shell scripting guidelines
- Default time window is 10 minutes if not specified by user
- Scripts handle errors via exit codes and STDERR
- Always present script output in a readable format to the user
