alias gb='git branch'
alias gs='git status'
alias gc='git checkout'
alias mai='git checkout main'
alias dev='git checkout develop'
alias gpl='git pull'
alias gf='git fetch'
alias gps='git push'
alias gpsu='git push --set-upstream origin $(git branch --show-current)'
alias gm='git merge'
alias gd='git diff'
alias gl='git log'
alias ga='git add'
alias gaa='git add -A'
alias grm='git rm --cached'
alias gst='git stash'
alias gsta='git stash apply'
alias com='git commit -m'
alias acom='gaa; git commit -am'
alias dpull='mai; pul; dev; mer main'

# Adds paths or patterns to .git/info/exclude (local-only ignore; must be untracked).
gil() {
  if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    echo "Not inside a git repo." >&2
    return 1
  fi
  if [[ $# -lt 1 ]]; then
    echo "Usage: gil <path-or-pattern> [more...]" >&2
    return 2
  fi

  local root file arg abs rel
  root=$(git rev-parse --show-toplevel) || return 1
  file="$root/.git/info/exclude"
  mkdir -p "$root/.git/info"
  touch "$file"

  for arg in "$@"; do
    rel="$arg"
    if [[ -e "$arg" ]]; then
      abs=${arg:A}
      if [[ "$abs" == "$root"* ]]; then
        rel=${abs#$root/}
      else
        echo "Path not in this repo: $arg" >&2
        continue
      fi
    fi
    rel=${rel#./}
    rel=${rel#/}
    [[ -z "$rel" ]] && continue
    if grep -Fxq "$rel" "$file"; then
      echo "Already excluded: $rel"
    else
      printf "%s\n" "$rel" >> "$file"
      echo "Added: $rel"
    fi
  done
}
