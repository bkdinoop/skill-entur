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

    # Convert to ISO 8601 format with current date and dynamic timezone
    local current_date current_timezone
    current_date=$(date +"%Y-%m-%d")
    current_timezone=$(date +"%z" | sed 's/\([+-][0-9][0-9]\)\([0-9][0-9]\)/\1:\2/')
    iso_datetime="${current_date}T${departure_time}:00${current_timezone}"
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
