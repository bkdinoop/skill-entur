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
  local endpoint="https://api.entur.io/geocoder/v2/autocomplete"

  # URL encode the query
  local encoded_query
  encoded_query=$(printf '%s' "${query}" | jq -sRr @uri)

  local response
  if ! response=$(curl -s "${endpoint}?text=${encoded_query}" \
    -H "ET-Client-Name: skill-entur"); then
    echo "Error: Failed to call Geocoder API" >&2
    return 1
  fi

  # Check if response is empty
  if [[ -z "${response}" ]]; then
    echo "Error: Empty response from Geocoder API" >&2
    return 1
  fi

  echo "${response}"
}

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
  jq -r '.features[]?
    | select(.properties.category != null)
    | select(.properties.category | type == "array")
    | select(.properties.category | contains(["onstreetBus"]) or contains(["railStation"]) or contains(["metroStation"]) or contains(["tramStop"]) or contains(["ferryStop"]) or contains(["busStation"]) or contains(["onstreetTram"]))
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

main() {
  if [[ $# -ne 1 ]]; then
    echo "Error: Usage: $0 \"stop name\"" >&2
    exit 1
  fi

  local stop_name="$1"

  # Validate input
  local pattern="^[a-zA-Z0-9æøåÆØÅ ,.'-]{1,200}$"
  if [[ ! "${stop_name}" =~ $pattern ]]; then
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

