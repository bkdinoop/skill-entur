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
  "query": "query { stopPlace(id: \\"${stop_id}\\") { estimatedCalls(timeRange: ${time_seconds}, numberOfDepartures: 20) { expectedDepartureTime destinationDisplay { frontText } serviceJourney { line { publicCode } transportMode } quay { publicCode } } } }"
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
        (.expectedDepartureTime | gsub("[+-][0-9]{2}:[0-9]{2}"; "Z") | fromdate | strftime("%H:%M")),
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
