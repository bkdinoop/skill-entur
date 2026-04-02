#!/usr/bin/env bash
set -euo pipefail

# Fetch current service disruptions in Norwegian public transport.
# Globals:
#   None
# Arguments:
#   None
# Outputs:
#   Table of disruptions to STDOUT
#   Error messages to STDERR
# Returns:
#   0 on success (even if no disruptions)
#   1 on API failure

# Call Entur SIRI-SX API to fetch disruptions.
# Globals:
#   None
# Arguments:
#   None
# Outputs:
#   XML response to STDOUT
#   Error messages to STDERR
# Returns:
#   0 on success
#   1 on API failure
call_siri_sx_api() {
  local endpoint="https://api.entur.io/realtime/v1/rest/sx"

  local response
  if ! response=$(curl -s "${endpoint}" \
    -H "ET-Client-Name: skill-entur"); then
    echo "Error: Failed to call SIRI-SX API" >&2
    return 1
  fi

  # Check if response is empty
  if [[ -z "${response}" ]]; then
    echo "Error: Empty response from SIRI-SX API" >&2
    return 1
  fi

  echo "${response}"
}

# Parse disruptions from XML response.
# Globals:
#   None
# Arguments:
#   stdin - XML response from API
# Outputs:
#   TSV data (lines, description, creation_time) to STDOUT
# Returns:
#   0 on success
parse_disruptions() {
  local xml_input
  xml_input=$(cat)

  # Save to temp file for xmllint processing
  local temp_file
  temp_file=$(mktemp)
  trap 'rm -f "${temp_file}"' EXIT
  echo "${xml_input}" > "${temp_file}"

  # Use xmllint to extract each situation element
  local situation_count
  situation_count=$(xmllint --xpath "count(//*[local-name()='PtSituationElement'])" "${temp_file}" 2>/dev/null || echo "0")

  if [[ "${situation_count}" == "0" ]]; then
    rm -f "${temp_file}"
    return 0
  fi

  # Process each situation element
  for ((i=1; i<=situation_count; i++)); do
    # Extract creation time for sorting
    local creation_time
    creation_time=$(xmllint --xpath "string(//*[local-name()='PtSituationElement'][${i}]/*[local-name()='CreationTime'])" "${temp_file}" 2>/dev/null || echo "")

    # Extract validity period
    local start_time
    start_time=$(xmllint --xpath "string(//*[local-name()='PtSituationElement'][${i}]//*[local-name()='StartTime'])" "${temp_file}" 2>/dev/null || echo "")
    local end_time
    end_time=$(xmllint --xpath "string(//*[local-name()='PtSituationElement'][${i}]//*[local-name()='EndTime'])" "${temp_file}" 2>/dev/null || echo "")

    # Strip timezone from times for comparison
    start_time=$(echo "${start_time}" | sed 's/[+-][0-9][0-9]:[0-9][0-9]$//' | sed 's/Z$//')
    end_time=$(echo "${end_time}" | sed 's/[+-][0-9][0-9]:[0-9][0-9]$//' | sed 's/Z$//')

    # Skip if not currently valid
    local current_time
    current_time=$(date -u +"%Y-%m-%dT%H:%M:%S")
    if [[ -n "${start_time}" && -n "${end_time}" ]]; then
      if [[ "${current_time}" < "${start_time}" || "${current_time}" > "${end_time}" ]]; then
        continue
      fi
    fi

    # Extract description (try Summary first, then Description)
    local description
    description=$(xmllint --xpath "string(//*[local-name()='PtSituationElement'][${i}]/*[local-name()='Summary'])" "${temp_file}" 2>/dev/null || echo "")
    if [[ -z "${description}" ]]; then
      description=$(xmllint --xpath "string(//*[local-name()='PtSituationElement'][${i}]/*[local-name()='Description'])" "${temp_file}" 2>/dev/null || echo "Unknown disruption")
    fi

    # Extract affected lines
    local line_count
    line_count=$(xmllint --xpath "count(//*[local-name()='PtSituationElement'][${i}]//*[local-name()='LineRef'])" "${temp_file}" 2>/dev/null || echo "0")

    local affected_lines=""
    if [[ "${line_count}" != "0" ]]; then
      for ((j=1; j<=line_count && j<=5; j++)); do
        local line_ref
        line_ref=$(xmllint --xpath "string(//*[local-name()='PtSituationElement'][${i}]//*[local-name()='LineRef'][${j}])" "${temp_file}" 2>/dev/null || echo "")
        if [[ -n "${line_ref}" ]]; then
          # Extract line number from ref (e.g., RUT:Line:1 -> 1)
          local line_num
          line_num=$(echo "${line_ref}" | sed 's/.*://')
          if [[ -z "${affected_lines}" ]]; then
            affected_lines="${line_num}"
          else
            affected_lines="${affected_lines}, ${line_num}"
          fi
        fi
      done
    fi

    # If no lines found, use "General" or check for affected networks
    if [[ -z "${affected_lines}" ]]; then
      affected_lines="General"
    fi

    # Output TSV: lines, description, creation_time
    printf "%s\t%s\t%s\n" "${affected_lines}" "${description}" "${creation_time}"
  done | sort -t$'\t' -k3 -r | head -20

  rm -f "${temp_file}"
}

# Format disruptions as a table.
# Globals:
#   None
# Arguments:
#   stdin - TSV data (lines, description)
# Outputs:
#   Formatted table to STDOUT
# Returns:
#   0 always
format_disruptions_table() {
  {
    printf "%-25s %-80s\n" "LINE/ROUTE" "DESCRIPTION"
    while IFS=$'\t' read -r lines description; do
      # Truncate description to 80 chars
      description="${description:0:80}"
      printf "%-25s %-80s\n" "${lines}" "${description}"
    done
  }
}

main() {
  # Call API
  local response
  if ! response=$(call_siri_sx_api); then
    exit 1
  fi

  # Parse and format results
  local parsed_output
  parsed_output=$(echo "${response}" | parse_disruptions)

  if [[ -z "${parsed_output}" ]]; then
    echo "No current disruptions"
    exit 0
  fi

  # Remove the creation_time column before formatting (it was only for sorting)
  echo "${parsed_output}" | cut -f1,2 | format_disruptions_table
}

main "$@"
