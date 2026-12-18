# This file must be used with "source bin/activate.fish" *from fish*
# (https://fishshell.com/). You cannot run it directly.
#
# Activates the micromamba env that ./scripts/install.sh set up under
# ../.runtime/.

function deactivate -d "Exit the 3dteethland env and return to normal shell environment"
    if test -n "$_OLD_VIRTUAL_PATH"
        set -gx PATH $_OLD_VIRTUAL_PATH
        set -e _OLD_VIRTUAL_PATH
    end
    if test -n "$_OLD_VIRTUAL_LD_LIBRARY_PATH"
        set -gx LD_LIBRARY_PATH $_OLD_VIRTUAL_LD_LIBRARY_PATH
        set -e _OLD_VIRTUAL_LD_LIBRARY_PATH
    else
        set -e LD_LIBRARY_PATH
    end

    if test -n "$_OLD_FISH_PROMPT_OVERRIDE"
        set -e _OLD_FISH_PROMPT_OVERRIDE
        if functions -q _old_fish_prompt
            functions -e fish_prompt
            functions -c _old_fish_prompt fish_prompt
            functions -e _old_fish_prompt
        end
    end

    set -e VIRTUAL_ENV
    set -e MAMBA_ROOT_PREFIX
    set -e VIRTUAL_ENV_PROMPT
    if test "$argv[1]" != "nondestructive"
        functions -e deactivate
    end
end

# Unset irrelevant variables.
deactivate nondestructive

set -l _repo_root (cd (dirname (status -f))/..; and pwd)
set -l _runtime_dir "$_repo_root/.runtime"
set -gx VIRTUAL_ENV "$_runtime_dir/micromamba/envs/3dteethland"
set -gx MAMBA_ROOT_PREFIX "$_runtime_dir/micromamba"
set -e _repo_root

if not test -x "$VIRTUAL_ENV/bin/python"
    echo "env not found at $VIRTUAL_ENV -- run ./scripts/install.sh first" >&2
    set -e VIRTUAL_ENV
    set -e MAMBA_ROOT_PREFIX
    exit 1
end

set -gx _OLD_VIRTUAL_PATH $PATH
# $_runtime_dir/bin carries the standalone `micromamba` launcher install.sh
# downloaded (install.sh's MICROMAMBA_BIN), separate from the env's own bin/.
set -gx PATH "$VIRTUAL_ENV/bin" "$_runtime_dir/bin" $PATH

if set -q LD_LIBRARY_PATH
    set -gx _OLD_VIRTUAL_LD_LIBRARY_PATH $LD_LIBRARY_PATH
end
set -gx LD_LIBRARY_PATH "$VIRTUAL_ENV/lib/python3.10/site-packages/torch/lib" "$VIRTUAL_ENV/lib" $LD_LIBRARY_PATH

if test -z "$VIRTUAL_ENV_DISABLE_PROMPT"
    functions -c fish_prompt _old_fish_prompt

    function fish_prompt
        set -l old_status $status
        printf "%s%s%s" (set_color 4B8BBE) '(3dteethland) ' (set_color normal)
        echo "exit $old_status" | .
        _old_fish_prompt
    end

    set -gx _OLD_FISH_PROMPT_OVERRIDE "$VIRTUAL_ENV"
    set -gx VIRTUAL_ENV_PROMPT '(3dteethland) '
end
