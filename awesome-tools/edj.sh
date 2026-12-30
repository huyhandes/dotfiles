#!/bin/bash

# Script to edit JSON files in YAML format and save back as JSON
# Requires yq, and an editor set in VISUAL or EDITOR

set -euo pipefail

# Declare temp file variables at script scope
temp_yaml=""
temp_json=""
editor=()

RED='\033[0;31m'
YELLOW='\033[1;33m'
NC='\033[0m'

# Function to print error message and exit
error_exit() {
    echo -e "${RED}Error: $1${NC}" >&2
    exit 1
}

# Function to print warning message
warn() {
    echo -e "${YELLOW}Warning: $1${NC}"
}

check_dependencies() {
    if ! command -v yq >/dev/null 2>&1; then
        error_exit "yq is not installed or not in PATH. Please install yq first."
    fi

    # Split into words because the value may carry flags, e.g. "code --wait"
    read -ra editor <<< "${VISUAL:-${EDITOR:-}}"

    if [[ ${#editor[@]} -eq 0 ]]; then
        error_exit "Neither VISUAL nor EDITOR is set."
    fi

    if ! command -v "${editor[0]}" >/dev/null 2>&1; then
        error_exit "Editor '${editor[0]}' is not installed or not in PATH."
    fi
}

validate_json_file() {
    local file="$1"

    [[ -f "$file" && -r "$file" ]] || error_exit "File '$file' does not exist or is not readable."
    yq -p json '.' "$file" >/dev/null 2>&1 || error_exit "File '$file' is not a valid JSON file."
}

main() {
    check_dependencies

    # Check if file argument is provided
    if [[ $# -eq 0 ]]; then
        error_exit "Usage: $0 <json_file>"
    fi

    local json_file="$1"

    # Validate the JSON file
    validate_json_file "$json_file"

    # Generate temporary filenames
    temp_yaml="/tmp/edit_json_$(date +%s)_$$.yaml"
    temp_json="${temp_yaml%.yaml}.json"

    # Ensure temp files are cleaned up on exit
    trap 'rm -f "$temp_yaml" "$temp_json"' EXIT

    # Convert JSON to YAML
    if ! yq -oy '.' "$json_file" > "$temp_yaml"; then
        error_exit "Failed to convert JSON to YAML."
    fi

    # Open YAML file for editing
    "${editor[@]}" "$temp_yaml"

    # Re-edit until the YAML is valid or the user gives up
    until yq '.' "$temp_yaml" >/dev/null 2>&1; do
        warn "The edited YAML file is not valid."
        read -p "Do you want to continue editing? (Y/n): " -n 1 -r
        echo
        if [[ $REPLY =~ ^[Nn]$ ]]; then
            echo "Aborting."; exit 0
        fi
        "${editor[@]}" "$temp_yaml"
    done

    # Check if the file is empty
    if [[ ! -s "$temp_yaml" ]]; then
        error_exit "YAML file is empty after editing. Aborting to prevent data loss."
    fi

    # Convert YAML back to JSON
    # A blank or missing second line marks a compact original
    local indent=$(awk 'NR == 2 && /[^[:space:]]/ { width = 2 } END { print width + 0 }' "$json_file")
    if ! yq --output-format json --indent "$indent" '.' "$temp_yaml" > "$temp_json"; then
        error_exit "Failed to convert YAML back to JSON. Original file is unchanged."
    fi
    # cp rather than mv keeps the original's permissions and symlink
    cp "$temp_json" "$json_file"
}

# Run main function with all arguments
main "$@"

