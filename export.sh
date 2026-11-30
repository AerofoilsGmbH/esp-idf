# This script should be sourced, not executed.

# shellcheck disable=SC2128,SC2169,SC2039,SC3054 # ignore array expansion warning
if [ -n "${BASH_SOURCE-}" ] && [ "${BASH_SOURCE[0]}" = "${0}" ]
then
    echo "This script should be sourced, not executed:"
    # shellcheck disable=SC2039,SC3054  # reachable only with bash
    echo ". ${BASH_SOURCE[0]}"
    exit 1
fi

# Attempt to identify the ESP-IDF directory
idf_path="."

shell_type="detect"

# shellcheck disable=SC2128,SC2169,SC2039,SC3054,SC3028 # ignore array expansion warning
if [ -n "${BASH_SOURCE-}" ]
then
    # shellcheck disable=SC3028,SC3054 # unreachable with 'dash'
    idf_path=$(dirname "${BASH_SOURCE[0]}")
    shell_type="bash"
elif [ -n "${ZSH_VERSION-}" ]
then
    # shellcheck disable=SC2296  # ignore parameter starts with '{' because it's zsh
    idf_path=$(dirname "${(%):-%x}")
    shell_type="zsh"
elif [ -n "${IDF_PATH-}" ]
then
    if [ -f "/.dockerenv" ]
    then
        echo "Using the IDF_PATH found in the environment as docker environment detected."
        idf_path=$IDF_PATH
    elif [ -n "${IDF_PATH_FORCE-}" ]
    then
        echo "Using the forced IDF_PATH found in the environment."
        idf_path=$IDF_PATH
    fi
fi

if [ ! -f "${idf_path}/tools/idf.py" ] ||
   [ ! -f "${idf_path}/tools/idf_tools.py" ] ||
   [ ! -f "${idf_path}/tools/activate.py" ]
then
    echo "Could not automatically detect IDF_PATH from script location. Please navigate to your ESP-IDF directory and run:"
    echo ". ./export.sh"
    if [ -n "${IDF_PATH-}" ]
    then
        echo
        echo "To use the IDF_PATH set in the environment, you can enforce it by setting 'export IDF_PATH_FORCE=1'"
    fi
    unset idf_path
    return 1
fi

# Optional fast path, enabled with IDF_EXPORT_CACHE=1: source the environment cached by a previous activation,
# without starting Python. The cache is used only when no ESP-IDF environment is active in this shell yet, and
# only until anything it was generated from changes (ESP-IDF scripts, tools.json, requirements, installed tools,
# Python virtual environments, python3). A cached activation skips the Python dependency check and the outdated
# tools report, which run again whenever the cache is regenerated.
# Run 'idf.py env-cache-clear' to delete the cache.
idf_export_cache=""
if [ "${IDF_EXPORT_CACHE-0}" = "1" ] && [ -z "${IDF_DEACTIVATE_FILE_PATH-}" ] && [ "$shell_type" != "detect" ]
then
    idf_export_abs=$(CDPATH='' cd -- "${idf_path}" >/dev/null 2>&1 && pwd -P)
    idf_export_tools=${IDF_TOOLS_PATH:-$HOME/.espressif}
    # The key covers inputs which are not files: the location, the shell, and the environment used by the activation.
    idf_export_key=$(printf '%s\n' "$idf_export_abs" "$shell_type" "${IDF_TOOLS_PATH-}" "${IDF_PYTHON_ENV_PATH-}" "$PATH" | cksum)
    idf_export_cache="${idf_export_tools}/export_cache/${idf_export_key%% *}.${shell_type}.sh"
    if [ -n "$idf_export_abs" ] && [ -f "$idf_export_cache" ]
    then
        idf_export_python=$(command -v python3 2>/dev/null)
        # -H: follow symlinked locations (e.g. a symlinked tools directory). The python3 symlink itself
        # is checked separately without following it, so relinking python3 to another version is detected.
        idf_export_changed=$(find -H \
            "$idf_export_abs/export.sh" \
            "$idf_export_abs/tools/activate.py" \
            "$idf_export_abs/tools/detect_python.sh" \
            "$idf_export_abs/tools/idf_tools.py" \
            "$idf_export_abs/tools/tools.json" \
            "$idf_export_abs/tools/cmake/version.cmake" \
            "$idf_export_abs/tools/export_utils" \
            "$idf_export_abs/tools/requirements" \
            "$idf_export_tools/tools" \
            "$idf_export_tools/python_env" \
            -maxdepth 4 -newer "$idf_export_cache" -print 2>/dev/null
            # Files directly in IDF_TOOLS_PATH, e.g. idf-env.json and espidf.constraints.*.txt
            find -H "$idf_export_tools" -maxdepth 1 -type f -newer "$idf_export_cache" -print 2>/dev/null
            if [ -n "$idf_export_python" ]
            then
                find "$idf_export_python" -prune -newer "$idf_export_cache" -print 2>/dev/null
            fi)
        if [ -z "$idf_export_changed" ]
        then
            echo "Activating ESP-IDF from cache (IDF_EXPORT_CACHE=1)"
            . "$idf_export_cache"
            unset idf_path idf_export_cache idf_export_abs idf_export_tools idf_export_key idf_export_python idf_export_changed
            return 0
        fi
    fi
fi

. "${idf_path}/tools/detect_python.sh"

# Evaluate the ESP-IDF environment set up by the activate.py script.
if [ -n "$idf_export_cache" ]
then
    idf_exports=$("$ESP_PYTHON" "${idf_path}/tools/activate.py" --export --shell $shell_type --cache-file "$idf_export_cache")
else
    idf_exports=$("$ESP_PYTHON" "${idf_path}/tools/activate.py" --export --shell $shell_type)
fi
eval "${idf_exports}"
unset idf_path idf_export_cache idf_export_abs idf_export_tools idf_export_key idf_export_python idf_export_changed
return 0
