# Makes Mise work in MSYS2/Cygwin; see
# https://github.com/jdx/mise/discussions/3961#discussioncomment-18223204
if [[ -n "$MSYSTEM" ]]; then
  () {
    # PowerShell-launched sessions may already have activated mise.
    [[ -z "${__MISE_ORIG_PATH+X}" ]] || return

    local command
    if command -v mise.exe >/dev/null 2>&1; then
      command="$(/usr/bin/cygpath -u "$(command -v mise.exe)")"
    fi
    [[ -x $command ]] || return

    typeset -g _MISE_EXE_UNIX=$command
    export MISE_EXE=$command MISE_SHELL=zsh

    __mise_fix_path() {
      export PATH="$(/usr/bin/cygpath -u -p "$PATH")"
    }

    # Non-interactive: shims only. Full hooks belong in interactive shells.
    if [[ ! -o interactive ]]; then
      local shims="$(/usr/bin/cygpath -u "$HOME/AppData/Local/mise/shims")"
      if [[ ":$PATH:" != *":$shims:"* ]]; then
        eval "$($command activate zsh --shims)"
        __mise_fix_path
      fi
      return
    fi

    # Writes the output of a command to a file if the binary changed since the last
    # run. A failed or empty run keeps the previous file.
    zmodload -F zsh/stat b:zstat
    local moddir=$1
    __zim_mise_generate() {
      local target=$1
      shift
      local stampfile=$moddir/.${target:t}.stamp tmpfile=$moddir/.${target:t}.tmp.$$
      local stamp="${command:A} $(zstat +mtime ${command:A})"
      [[ -s $target && -r $stampfile && "$(<$stampfile)" == "$stamp" ]] && return 1
      if "$@" >|$tmpfile && [[ -s $tmpfile ]]; then
        command mv -f $tmpfile $target && print -r -- $stamp >|$stampfile
      else
        command rm -f $tmpfile
        return 1
      fi
    }

    # Cache patched activate (current mise inlines the exe path and has no
    # static export PATH= line; hook-env is what rewrites PATH).
    __zim_mise_msys_activate() {
      setopt LOCAL_OPTIONS PIPE_FAIL
      $command activate zsh |
        sed -E "s@[A-Za-z]:\\\\[^\"']*\\\\mise\\.exe@${command}@g"
    }
    local activatefile=$moddir/mise-activate.zsh
    if __zim_mise_generate $activatefile __zim_mise_msys_activate; then
      zcompile -UR $activatefile
    fi
    unfunction __zim_mise_msys_activate
    source $activatefile
    export MISE_EXE=$command MISE_SHELL=zsh

    # hook-env and mise deactivate|shell emit Windows PATH. Convert after each.
    if (($+functions[_mise_hook])); then
      functions[_mise_hook_raw]=$functions[_mise_hook]
      _mise_hook() {
        _mise_hook_raw "$@"
        __mise_fix_path
      }
    fi
    if (($+functions[mise])); then
      functions[_mise_cmd_raw]=$functions[mise]
      mise() {
        _mise_cmd_raw "$@"
        __mise_fix_path
      }
    fi
    __mise_fix_path

    local compfile=$moddir/functions/_mise
    [[ -d ${compfile:h} ]] || mkdir -p ${compfile:h}
    if __zim_mise_generate $compfile $command complete --shell zsh; then
      print -u2 -PR "* Detected a new version of 'mise'. Regenerated completions."
    fi
    unfunction __zim_mise_generate
    fpath+=(${compfile:h})
  } ${0:h}

elif ((${+commands[mise]})); then
  () {
    local command=${commands[mise]}

    if [[ ! -o interactive ]]; then
      eval "$($command activate zsh --shims)"
      return
    fi

    # mise: prefer the global version over one pinned for the current directory
    local MATCH MBEGIN MEND
    local -a match mbegin mend
    if [[ $command =~ '^(.*/installs/[^/]+)/([^/]+)(/.*)$' ]]; then
      local tooldir=$match[1] version=$match[2] rest=$match[3]
      # some tools repeat the version number further down the path
      local from=${${:-$tooldir/$version}:A:t} to=${${:-$tooldir/global}:A:t}
      local global=$tooldir/global${rest//$from/$to}
      [[ -x $global ]] && command=$global
    fi

    # Writes the output of a command to a file if the binary changed since the last
    # run. A failed or empty run keeps the previous file.
    zmodload -F zsh/stat b:zstat
    local moddir=$1
    __zim_mise_generate() {
      local target=$1
      shift
      local stampfile=$moddir/.${target:t}.stamp tmpfile=$moddir/.${target:t}.tmp.$$
      local stamp="${command:A} $(zstat +mtime ${command:A})"
      [[ -s $target && -r $stampfile && "$(<$stampfile)" == "$stamp" ]] && return 1
      if "$@" >|$tmpfile && [[ -s $tmpfile ]]; then
        command mv -f $tmpfile $target && print -r -- $stamp >|$stampfile
      else
        command rm -f $tmpfile
        return 1
      fi
    }

    local activatefile=$moddir/mise-activate.zsh
    if __zim_mise_generate $activatefile $command activate zsh; then
      zcompile -UR $activatefile
    fi

    source $activatefile
    source <($command hook-env -s zsh)

    local compfile=$moddir/functions/_mise
    [[ -d ${compfile:h} ]] || mkdir -p ${compfile:h}
    if __zim_mise_generate $compfile $command complete --shell zsh; then
      print -u2 -PR "* Detected a new version of 'mise'. Regenerated completions."
    fi
    unfunction __zim_mise_generate
    fpath+=(${compfile:h})
  } ${0:h}
fi
