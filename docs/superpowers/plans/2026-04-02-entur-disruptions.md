# Entur Disruptions Feature Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add disruption checking functionality to the Entur skill that displays the 20 most recent active service disruptions across Norwegian public transport.

**Architecture:** New standalone script (get-disruptions.sh) calls Entur SIRI-SX API and parses XML to display disruptions in table format, while the Claude skill is updated to detect and handle disruption queries.

**Tech Stack:** Bash, curl, xmllint, Entur SIRI-SX API (Real-Time Data)

---

## File Structure

**New files to create:**
1. `.claude/skills/entur/scripts/get-disruptions.sh` - Disruption fetching via SIRI-SX API with XML parsing and table output

**Files to modify:**
2. `.claude/skills/entur/SKILL.md` - Add disruption query type, update triggers and execution flow
3. `CLAUDE.md` - Add disruption query documentation

---

## Task 1: Create get-disruptions.sh Script

**Files:**
- Create: `.claude/skills/entur/scripts/get-disruptions.sh`

- [ ] **Step 1: Create script skeleton with strict mode**

```bash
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

main() {
  echo "Script initialized"
}

main "$@"
```

- [ ] **Step 2: Make script executable and test**

```bash
# Make script executable
chmod +x .claude/skills/entur/scripts/get-disruptions.sh

# Test basic execution
./.claude/skills/entur/scripts/get-disruptions.sh
# Expected: "Script initialized"
```

- [ ] **Step 3: Add API call function**

Add this function before `main`:

```bash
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
```

Update `main` to call the API:

```bash
main() {
  # Call API
  local response
  if ! response=$(call_siri_sx_api); then
    exit 1
  fi

  # For now, just output response length
  echo "Received XML response: ${#response} bytes"
}

main "$@"
```

- [ ] **Step 4: Test API call**

```bash
# Test API call
./.claude/skills/entur/scripts/get-disruptions.sh
# Expected: "Received XML response: XXXXX bytes" (large number)

# Verify XML structure
./.claude/skills/entur/scripts/get-disruptions.sh | head -1
# Expected: Should not show "Received..." but we're calling main, so it will
```

Actually, let me fix step 4:

```bash
# Test API call by modifying main temporarily to output raw XML
# Modify main to: echo "${response}" | head -20
# Then run:
./.claude/skills/entur/scripts/get-disruptions.sh | head -20
# Expected: XML starting with <?xml version

# Change main back to the version in Step 3
```

- [ ] **Step 5: Add XML parsing functions**

Add these functions before `main`:

```bash
# Parse disruptions from XML response.
# Globals:
#   None
# Arguments:
#   stdin - XML response from API
# Outputs:
#   TSV data (lines, description) to STDOUT
# Returns:
#   0 on success
parse_disruptions() {
  local xml_input
  xml_input=$(cat)

  # Save to temp file for xmllint processing
  local temp_file
  temp_file=$(mktemp)
  echo "${xml_input}" > "${temp_file}"

  # Extract disruptions using xmllint
  # Get all PtSituationElement nodes and extract Summary and affected LineRefs
  local disruptions
  disruptions=$(xmllint --xpath "//*[local-name()='PtSituationElement']" "${temp_file}" 2>/dev/null || echo "")

  rm -f "${temp_file}"

  if [[ -z "${disruptions}" ]]; then
    return 0
  fi

  # Process each disruption element
  echo "${disruptions}" | while IFS= read -r line; do
    # This is a simplified parser - we'll need to extract Summary and LineRef
    # For now, just pass through
    echo "${line}"
  done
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
```

- [ ] **Step 6: Improve XML parsing with proper extraction**

Replace the `parse_disruptions` function with this complete implementation:

```bash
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
```

- [ ] **Step 7: Update main to use parsing functions**

Replace `main` with:

```bash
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
```

- [ ] **Step 8: Test complete script**

```bash
# Test with live API
./.claude/skills/entur/scripts/get-disruptions.sh
# Expected: Table with current disruptions or "No current disruptions"

# Verify table formatting
./.claude/skills/entur/scripts/get-disruptions.sh | head -5
# Expected: Header row plus up to 4 disruption rows

# Count disruptions returned
./.claude/skills/entur/scripts/get-disruptions.sh | tail -n +2 | wc -l
# Expected: Number <= 20
```

- [ ] **Step 9: Commit get-disruptions.sh**

```bash
git add .claude/skills/entur/scripts/get-disruptions.sh
git commit -m "feat: add get-disruptions.sh for service disruptions

- SIRI-SX API integration with ET-Client-Name header
- Parse XML response to extract active disruptions
- Filter to currently valid disruptions only
- Sort by creation time, limit to 20 most recent
- Format output as aligned table with LINE/ROUTE and DESCRIPTION"
```

---

## Task 2: Update Claude Skill for Disruptions

**Files:**
- Modify: `.claude/skills/entur/SKILL.md`

- [ ] **Step 1: Update frontmatter description**

Change line 3 from:

```yaml
description: Query Norwegian public transport departures and search for stops using Entur API. Use when user asks about trains, buses, departures from Norwegian locations, or wants to search for stops/stations.
```

To:

```yaml
description: Query Norwegian public transport departures, search for stops, and check service disruptions using Entur API. Use when user asks about trains, buses, departures from Norwegian locations, wants to search for stops/stations, or check for disruptions/delays.
```

- [ ] **Step 2: Add disruption trigger keywords**

After line 16, add a new bullet point:

```markdown
- User wants to check for service disruptions or delays
- Keywords: "disruptions", "delays", "issues", "problems", "service status", "cancellations"
```

- [ ] **Step 3: Update execution flow to add disruption query type**

Replace "Step 1: Understand User Intent" section (lines 22-26) with:

```markdown
### Step 1: Understand User Intent

Determine if the user wants:
1. **Departures** - show upcoming departures from a stop
2. **Search only** - just find and display matching stops
3. **Disruptions** - show current service disruptions across Norway

If disruptions requested, skip to Step 4 (Get Disruptions).
Otherwise, proceed to Step 2 (Search for Stop).
```

- [ ] **Step 4: Add new Step 4 for disruptions**

After the existing "Step 3: Get Departures" section (after line 74), add:

```markdown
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
```

- [ ] **Step 5: Add disruption example**

After "Example 3: Ambiguous Stop Name" (after line 130), add:

```markdown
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
```

- [ ] **Step 6: Update Notes section**

Change line 134 from:

```markdown
- Scripts are in `.claude/skills/entur/scripts/` directory and must be executable
```

To:

```markdown
- Scripts are in `.claude/skills/entur/scripts/` directory and must be executable (search-stop.sh, get-departures.sh, get-disruptions.sh)
```

- [ ] **Step 7: Test SKILL.md changes**

```bash
# Verify file is valid markdown
cat .claude/skills/entur/SKILL.md | head -10
# Expected: Should see updated frontmatter with disruptions mentioned

# Verify all examples are present
grep -c "Example" .claude/skills/entur/SKILL.md
# Expected: 4 (was 3, now 4 with disruption example)
```

- [ ] **Step 8: Commit SKILL.md update**

```bash
git add .claude/skills/entur/SKILL.md
git commit -m "feat: add disruption checking to Entur skill

- Update skill description to include disruptions
- Add disruption trigger keywords
- Update execution flow with disruption query type
- Add Example 4 showing disruption query
- Update notes to list all three scripts"
```

---

## Task 3: Update CLAUDE.md Documentation

**Files:**
- Modify: `CLAUDE.md`

- [ ] **Step 1: Add disruption query type to CLAUDE.md**

After line 104 (after "Search Queries" section), add:

```markdown
3. **Disruption Queries** - "What are the current disruptions?"
   - Fetches service disruptions across Norway
   - Displays 20 most recent active disruptions
   - No stop search required
```

- [ ] **Step 2: Add get-disruptions.sh to scripts list**

After line 109, add:

```markdown
- `.claude/skills/entur/scripts/get-disruptions.sh` - Check service disruptions
```

- [ ] **Step 3: Test CLAUDE.md changes**

```bash
# Verify file has all three query types
grep -c "Queries" CLAUDE.md
# Expected: 3 (Departure, Search, Disruption)

# Verify all three scripts listed
grep -c "get-" CLAUDE.md
# Expected: 2 (get-departures.sh, get-disruptions.sh)
```

- [ ] **Step 4: Commit CLAUDE.md update**

```bash
git add CLAUDE.md
git commit -m "docs: add disruption query type to CLAUDE.md

- Document disruption queries as third query type
- Add get-disruptions.sh to scripts list
- Clarify that disruption queries don't require stop search"
```

---

## Final Verification

- [ ] **Step 1: Verify all files and changes**

```bash
# Verify new script exists and is executable
ls -la .claude/skills/entur/scripts/get-disruptions.sh
# Expected: -rwxr-xr-x ... get-disruptions.sh

# Verify all three scripts present
ls -la .claude/skills/entur/scripts/
# Expected: search-stop.sh, get-departures.sh, get-disruptions.sh

# Test the new script
./.claude/skills/entur/scripts/get-disruptions.sh
# Expected: Table with disruptions or "No current disruptions"
```

- [ ] **Step 2: Test skill integration conceptually**

```bash
# Verify skill mentions disruptions
grep -i "disruption" .claude/skills/entur/SKILL.md | wc -l
# Expected: Multiple occurrences (at least 10)

# Verify CLAUDE.md mentions all three query types
grep "Queries" CLAUDE.md
# Expected: Should see Departure, Search, and Disruption
```

- [ ] **Step 3: Create final commit if needed**

```bash
# Check for any uncommitted changes
git status
# If there are uncommitted changes, review and commit
```

---

## Completion

All tasks complete. The implementation includes:

1. ✅ `.claude/skills/entur/scripts/get-disruptions.sh` - Disruption fetching with SIRI-SX API, XML parsing, table formatting
2. ✅ Updated `.claude/skills/entur/SKILL.md` - Disruption query type, triggers, execution flow, Example 4
3. ✅ Updated `CLAUDE.md` - Disruption query documentation

The Entur skill now supports three query types: departures, stop search, and disruption checking.
