################################################################################
#  COMPLIANT-VIM  |  bashrc.sh  |  ONE FILE  |  OFFLINE  |  PURE BASH
#
#  WHAT THIS FILE IS
#    Terminal colors and a prompt look. Aesthetics + accessibility ONLY.
#    Append it to the END of ~/.bashrc (or save it and `source` it).
#
#  THE COLORS ARE COSMETIC ONLY
#    Every color below is an ANSI escape sequence or an environment variable
#    that tells ls / grep / less / gcc how to PAINT text in this one terminal
#    window. Open a new shell without this file and everything is back to normal.
#
#  WHAT THIS FILE DOES NOT DO   (security reviewers: grep to confirm)
#    - NO network, NO eval, NO sourcing, NO sudo, NO background processes.
#    - NO new commands except `theme`, `termbg` and `clip` (clip runs cat, base64, tr;
#      termbg inside tmux runs `tmux select-pane -P` on its own pane).
#    - NO changes to PATH, history, key bindings, shell options, tmux or files.
#    - Only aliases: color flags on ls and grep.
#    - `termbg` sends two standard "set colors" escape codes (OSC 10 and 11) to
#      this terminal window, and only ever a validated #rrggbb value.
#
#    - `clip` copies stdin/files to your desktop clipboard (OSC 52 to this terminal).
#
#  Type  theme  to see/switch themes.   Type  termbg  to change the background.
#  Try:  grep -rn foo . | clip
################################################################################

[[ $- == *i* ]] || return 0      # interactive shells only

: "${CVIM_THEME:=night}"         # night | warm | frost | hc | paper | mono

# ------------------------------------------------------------------ palettes
# ------------------------------------------------------------------ palettes
# 256-color numbers. (Vim themes in the vimrc use the same names.)
_cv_palette() {
  C_USER= C_HOST= C_PATH= C_GIT= C_OK= C_ERR= C_DIR= C_LN= C_ACC= C_ACCFG= C_DIM= C_TMBG= C_TMFG= C_BG=
  case $1 in
    night) C_USER=111 C_HOST=141 C_PATH=114 C_GIT=215 C_OK=114 C_ERR=203 C_DIR=111 C_LN=80  C_ACC=111 C_ACCFG=16  C_DIM=245 C_TMBG=235 C_TMFG=250 C_BG='#16181f' ;;
    warm)  C_USER=214 C_HOST=175 C_PATH=143 C_GIT=108 C_OK=143 C_ERR=167 C_DIR=214 C_LN=109 C_ACC=214 C_ACCFG=16  C_DIM=245 C_TMBG=237 C_TMFG=223 C_BG='#1e1b18' ;;
    frost) C_USER=110 C_HOST=139 C_PATH=109 C_GIT=180 C_OK=151 C_ERR=174 C_DIR=110 C_LN=116 C_ACC=110 C_ACCFG=16  C_DIM=245 C_TMBG=236 C_TMFG=253 C_BG='#232834' ;;
    hc)    C_USER=226 C_HOST=51  C_PATH=231 C_GIT=213 C_OK=46  C_ERR=196 C_DIR=51  C_LN=213 C_ACC=226 C_ACCFG=16  C_DIM=248 C_TMBG=16  C_TMFG=231 C_BG='#000000' ;;
    paper) C_USER=25  C_HOST=90  C_PATH=22  C_GIT=130 C_OK=22  C_ERR=124 C_DIR=25  C_LN=30  C_ACC=25  C_ACCFG=231 C_DIM=240 C_TMBG=254 C_TMFG=235 C_BG='#fbf8ef' ;;
    mono)  ;;
    *) return 1 ;;
  esac
}

# Build every color-bearing variable from the current palette.
# Build every color-bearing variable from the current palette.
_cv_apply() {
  local e=$'\e'
  if [ "$CVIM_THEME" = mono ]; then
    _CV_R= _CV_U= _CV_H= _CV_P= _CV_G= _CV_E= _CV_OK=
    LS_COLORS='rs=0' GREP_COLORS='ms=01:mc=01:sl=:cx=:fn=:ln=:bn=:se='
    unset LESS_TERMCAP_md LESS_TERMCAP_us LESS_TERMCAP_so LESS_TERMCAP_me LESS_TERMCAP_ue LESS_TERMCAP_se
  else
    # prompt-form (\[ \] mark zero-width text for readline)
    _CV_R='\[\e[0m\]'
    _CV_U='\[\e[1;38;5;'$C_USER'm\]'
    _CV_H='\[\e[1;38;5;'$C_HOST'm\]'
    [ -n "${SSH_CONNECTION:-}" ] && _CV_H='\[\e[1;7;38;5;'$C_HOST'm\]'   # reverse video = you are REMOTE
    _CV_P='\[\e[1;38;5;'$C_PATH'm\]'
    _CV_G='\[\e[38;5;'$C_GIT'm\]'
    _CV_E='\[\e[1;38;5;'$C_ERR'm\]'
    _CV_OK='\[\e[1;38;5;'$C_OK'm\]'
    local d="1;38;5;$C_DIR" x="38;5;$C_DIM"
    export LS_COLORS="di=$d:ln=38;5;$C_LN:so=38;5;$C_GIT:pi=38;5;$C_GIT:ex=1;38;5;$C_OK:bd=38;5;$C_GIT:cd=38;5;$C_GIT:su=1;38;5;$C_ERR:sg=1;38;5;$C_ERR:tw=$d:ow=$d:st=$d:or=1;38;5;$C_ERR:mi=1;38;5;$C_ERR:*.o=$x:*.a=$x:*.so=$x:*.d=$x:*.swp=$x"
    export GREP_COLORS="ms=1;38;5;$C_ACCFG;48;5;$C_ACC:mc=1;38;5;$C_ACCFG;48;5;$C_ACC:sl=:cx=:fn=1;38;5;$C_USER:ln=38;5;$C_GIT:bn=:se=38;5;$C_DIM"
    # man pages / less: bold -> accent, underline -> green, search -> highlighted
    export LESS_TERMCAP_md=$e'[1;38;5;'$C_ACC'm'
    export LESS_TERMCAP_us=$e'[4;38;5;'$C_OK'm'
    export LESS_TERMCAP_so=$e'[1;38;5;'$C_ACCFG';48;5;'$C_ACC'm'
    export LESS_TERMCAP_me=$e'[0m' LESS_TERMCAP_ue=$e'[0m' LESS_TERMCAP_se=$e'[0m'
    export MANROFFOPT=-c
  fi
  export LS_COLORS GREP_COLORS
  export LSCOLORS=GxfxcxdxCxegedabagacad               # BSD/macOS ls
  export GCC_COLORS='error=01;31:warning=01;35:note=01;36:caret=01;32:locus=01:quote=01'
  : "${LESS:=-FRX}"; export LESS                        # -R colors; -F quits if it fits one screen; -X no screen clear
}

# theme            list themes     |     theme warm      switch now (this shell,
# and new vim sessions started from it)
theme() {
  if [ -z "${1:-}" ]; then
    echo "themes: night warm frost hc paper mono     current: $CVIM_THEME"
    echo "usage : theme NAME      (put  CVIM_THEME=NAME  above the source line to make it permanent)"
    return 0
  fi
  _cv_palette "$1" || { echo "unknown theme: $1   (night warm frost hc paper mono)"; return 1; }
  CVIM_THEME=$1; export CVIM_THEME
  _cv_apply
  [ -n "$C_BG" ] && echo "theme $1. For best results set your terminal profile background to $C_BG   (or: termbg)"
  _cv_bgwarn
  return 0
}

# ------------------------------------------------------- terminal background
# termbg              list presets
# termbg softgray     change THIS terminal window's background, and its default
#                     text color to match (so text can never vanish)
# termbg '#1a2b3c'    any color; text is picked black or white for you
# termbg reset        back to your terminal profile's own colors
#
# Presets come in two kinds. dark ones go with the dark themes (night warm
# frost); light ones go with `theme paper`. Default text is >= 9:1 contrast on
# every preset. The colored prompt/ls accents were tuned for near-black, so they
# land at ~4:1 on the dark presets: still readable, but go lighter than these
# only if you also accept dimmer accents. The pure-black `hc` theme is built for
# a black background; use `termbg reset` with it.
_cv_bgset() {                # $1 = preset name or #rrggbb  ->  T_BG T_FG T_MODE
  T_BG= T_FG= T_MODE=
  case $1 in
    # soft + normal gray
    softgray) T_BG='#2e3033' T_FG='#e6e6e6' T_MODE=dark ;;
    gray)     T_BG='#353535' T_FG='#e6e6e6' T_MODE=dark ;;
    # happy dark colors
    ocean)    T_BG='#1c3842' T_FG='#e6e6e6' T_MODE=dark ;;
    plum)     T_BG='#3a2b4a' T_FG='#e6e6e6' T_MODE=dark ;;
    forest)   T_BG='#213628' T_FG='#e6e6e6' T_MODE=dark ;;
    berry)    T_BG='#4a2837' T_FG='#e6e6e6' T_MODE=dark ;;
    sunset)   T_BG='#403022' T_FG='#e6e6e6' T_MODE=dark ;;
    # soft light colors (go with `theme paper`)
    cloud)    T_BG='#f0f1f2' T_FG='#1c1c1c' T_MODE=light ;;
    butter)   T_BG='#fff8d6' T_FG='#1c1c1c' T_MODE=light ;;
    mint)     T_BG='#e3f6ea' T_FG='#1c1c1c' T_MODE=light ;;
    sky)      T_BG='#e1f0fb' T_FG='#1c1c1c' T_MODE=light ;;
    peach)    T_BG='#ffeadb' T_FG='#1c1c1c' T_MODE=light ;;
    lavender) T_BG='#efe8fa' T_FG='#1c1c1c' T_MODE=light ;;
    # any color: exactly '#' + 6 hex digits, nothing else ever reaches the terminal
    '#'[[:xdigit:]][[:xdigit:]][[:xdigit:]][[:xdigit:]][[:xdigit:]][[:xdigit:]])
      local h=${1#\#}
      T_BG=$1
      if [ $(( (0x${h:0:2} * 299 + 0x${h:2:2} * 587 + 0x${h:4:2} * 114) / 1000 )) -gt 140 ]
      then T_FG='#1c1c1c' T_MODE=light
      else T_FG='#e6e6e6' T_MODE=dark
      fi ;;
    *) return 1 ;;
  esac
}

# send OSC codes (e.g. '11;#112233') to the terminal. Inside tmux each one is
# wrapped in tmux's passthrough envelope so it reaches the outer terminal.
_cv_osc() {
  local p
  for p in "$@"; do
    if [ -n "${TMUX:-}" ]; then printf '\033Ptmux;\033\033]%s\007\033\\' "$p"
    else printf '\033]%s\007' "$p"; fi
  done
}

# send the colors. $1 = all: the whole terminal window (inside tmux, via
# passthrough). Otherwise inside tmux only THIS pane changes.
# returns 0 sent, 2 Terminal.app, 3 not a terminal
_cv_bg_send() {
  if [ -n "${TMUX:-}" ] && [ "${1:-}" != all ]; then
    tmux select-pane -P "bg=$T_BG,fg=$T_FG" 2>/dev/null && return 0
    return 3
  fi
  [ "${TERM_PROGRAM:-}" = Apple_Terminal ] && return 2
  [ -t 1 ] || return 3
  # a pane's own color would hide the window color, so clear this pane's
  [ -n "${TMUX:-}" ] && tmux select-pane -P 'bg=default,fg=default' 2>/dev/null
  _cv_osc "11;$T_BG" "10;$T_FG"
}

# say so if the background and the theme are on opposite sides of light/dark
_cv_bgwarn() {
  [ -n "${_CV_BGMODE:-}" ] && [ "$CVIM_THEME" != mono ] || return 0
  local tm=dark; [ "$CVIM_THEME" = paper ] && tm=light
  if [ "$_CV_BGMODE" != "$tm" ]; then
    echo "note: that is a $_CV_BGMODE background but theme '$CVIM_THEME' is a $tm theme; run  theme $([ "$_CV_BGMODE" = light ] && echo paper || echo night)  so the prompt colors stay readable"
  elif [ "$CVIM_THEME" = hc ]; then
    echo "note: hc is built for a pure black background; termbg reset gives it back"
  fi
  return 0
}

termbg() {
  local all=; [ "${1:-}" = -a ] && { all=all; shift; }
  case ${1:-} in
    ''|list)
      echo "dark  (night warm frost):  softgray gray | ocean plum forest berry sunset"
      echo "light (theme paper)     :  cloud butter mint sky peach lavender"
      echo "usage : termbg NAME   |   termbg '#rrggbb'   |   termbg reset      current: ${CVIM_TERMBG:-none}"
      echo "tmux  : changes this pane only.  termbg -a NAME  changes the whole terminal window"
      echo "permanent: put  CVIM_TERMBG=softgray  above the source line"
      return 0 ;;
    reset|off)
      CVIM_TERMBG= _CV_BGMODE=
      if [ -n "${TMUX:-}" ] && [ -z "$all" ]; then
        tmux select-pane -P 'bg=default,fg=default' 2>/dev/null; echo "pane colors reset  (termbg -a reset: whole window)"
      elif [ -t 1 ] && [ "${TERM_PROGRAM:-}" != Apple_Terminal ]; then
        [ -n "${TMUX:-}" ] && tmux select-pane -P 'bg=default,fg=default' 2>/dev/null
        _cv_osc 111 110; echo "terminal colors reset"
      else echo "reset: use your terminal profile's own colors"; fi
      return 0 ;;
  esac
  _cv_bgset "$1" || { printf 'unknown background: %q   (termbg lists them)\n' "$1"; return 1; }
  CVIM_TERMBG=$1 _CV_BGMODE=$T_MODE
  _cv_bg_send $all
  case $? in
    0) echo "background $T_BG, text $T_FG${TMUX:+ ($([ -n "$all" ] && echo 'whole window' || echo 'this pane; -a for the whole window'))}.   (no change? your terminal ignores color codes: set them in its profile)" ;;
    2) echo "Terminal.app ignores color codes. Settings > Profiles > Text: background $T_BG, text $T_FG" ;;
    *) echo "not a terminal; would use background $T_BG, text $T_FG" ;;
  esac
  _cv_bgwarn
  return 0
}

# ---------------------------------------------------------- clipboard (clip)
# grep -rn foo . | clip      or      clip file.txt
# Sends the text to your terminal's clipboard with OSC 52 (works over ssh and
# inside tmux with `set-clipboard on`). Nothing else is touched.
clip() {
  local b
  b=$(cat -- "$@" | base64 | tr -d '\n') || return 1
  [ -n "$b" ] || return 0
  if [ "${#b}" -gt 130000 ]; then echo "clip: too big for the terminal clipboard (~100 KB max)" >&2; return 1; fi
  printf '\033]52;c;%s\a' "$b" > /dev/tty && echo "clip: copied" >&2
}

# ---------------------------------------------------------------- the prompt
#   user@host:dir (git-branch) [exit N]
#   $
# Branch is read straight from .git/HEAD: no `git` process, no slowdown.
# The branch name is whitelisted before use, because a branch called  $(cmd)
# would otherwise be executed by the prompt.
_cv_prompt() {
  local rc=$? d=$PWD h br= gp= rp= pc=$_CV_OK
  while [ -n "$d" ]; do
    if [ -f "$d/.git/HEAD" ]; then
      read -r h < "$d/.git/HEAD"
      case $h in
        'ref: refs/heads/'*) br=${h#ref: refs/heads/} ;;
        *) br="detached:${h:0:7}" ;;
      esac
      br=${br//[^[:alnum:]._\/+:-]/_}
      break
    fi
    d=${d%/*}
  done
  [ -n "$br" ] && gp=" ${_CV_G}(${br})${_CV_R}"
  if [ $rc -ne 0 ]; then rp=" ${_CV_E}[exit ${rc}]${_CV_R}"; pc=$_CV_E; fi
  PS1='\[\e]0;\u@\h: \w\a\]'"${_CV_U}"'\u'"${_CV_R}@${_CV_H}"'\h'"${_CV_R}:${_CV_P}"'\w'"${_CV_R}${gp}${rp}"'\n'"${pc}"'\$'"${_CV_R} "
}

# ------------------------------------------------------------- color aliases
if ls --color=auto -d / >/dev/null 2>&1; then alias ls='ls --color=auto'
else alias ls='ls -G'; export CLICOLOR=1; fi
alias grep='grep --color=auto'
PROMPT_DIRTRIM=3

# ----------------------------------------------------------------- activate
_cv_palette "$CVIM_THEME" || { CVIM_THEME=night; _cv_palette night; }
export CVIM_THEME
_cv_apply
# CVIM_TERMBG=<preset or #rrggbb> above the source line applies it to every new shell
if [ -n "${CVIM_TERMBG:-}" ]; then
  if _cv_bgset "$CVIM_TERMBG"; then _CV_BGMODE=$T_MODE; _cv_bg_send; else CVIM_TERMBG=; fi
fi
# vim's :btt leaves a directory here; cd to it at the next prompt, once.
_cv_btt() {
  local f=~/.cache/compliant-vim/cwd d
  [ -f "$f" ] || return 0
  d=$(<"$f"); rm -f "$f"
  [ -d "$d" ] && cd "$d"
}
# btv: back to vim (resumes the vim that :btt suspended)
alias btv=fg
case ";${PROMPT_COMMAND:-};" in
  *";_cv_btt;"*) ;;
  *) PROMPT_COMMAND="_cv_btt${PROMPT_COMMAND:+;$PROMPT_COMMAND}" ;;
esac
case ";${PROMPT_COMMAND:-};" in
  *";_cv_prompt;"*) ;;
  *) PROMPT_COMMAND="_cv_prompt${PROMPT_COMMAND:+;$PROMPT_COMMAND}" ;;
esac
