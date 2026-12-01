alias rm='rm -i'
alias cp='cp -i'
alias mv='mv -i'

alias ...='cd ../'
alias grep='grep --color=auto'
alias ls='ls -G -p'
alias ll='ls -lhA'

alias fuck='sudo $(fc -ln -1 -1)'
alias asdf='echo "Focus..."'

alias d='cd ~/dev'
alias zrc='source ~/.zshrc'
alias vzrc='vim ~/.zshrc'

alias pni='pnpm -w install && pnpm install'
alias pnb='pnpm build'
alias pnib='pni && pnb'
alias pns='pnpm -w sanity'
alias k='kubectl'
alias kx='kubectx'
alias run='pn tsx'
alias gci='aws sts get-caller-identity'
alias checkskill='npx tessl skill review'

brup() {
  local skip_casks=("brave-browser")
  local skip_formulae=("coder")

  brew update
  echo "~~~ Upgrading all casks ~~~"
  for cask in $(brew list --cask); do
    if [[ " ${skip_casks[*]} " == *" $cask "* ]]; then
      echo "--- Skipping $cask (in skip list) ---"
      continue
    fi
    echo "---"
    echo "Upgrading $cask..."
    brew upgrade --cask "$cask"
  done
  echo "~~~ Upgrading all formulae ~~~"
  for form in $(brew list --formula); do
    if [[ " ${skip_formulae[*]} " == *" $form "* ]]; then
      echo "--- Skipping $form (in skip list) ---"
      continue
    fi
    echo "---"
    echo "Upgrading $form..."
    brew upgrade --formula "$form"
  done
  echo "brup done!"
}

mkcd() {
  mkdir -p "$1" && cd "$1"
}

extract() {
  if [ -f "$1" ]; then
    case "$1" in
      *.tar.bz2) tar xjf "$1" ;;
      *.tar.gz)  tar xzf "$1" ;;
      *.bz2)     bunzip2 "$1" ;;
      *.rar)     unrar x "$1" ;;
      *.gz)      gunzip "$1" ;;
      *.tar)     tar xf "$1" ;;
      *.tbz2)    tar xjf "$1" ;;
      *.tgz)     tar xzf "$1" ;;
      *.zip)     unzip "$1" ;;
      *.Z)       uncompress "$1" ;;
      *.7z)      7z x "$1" ;;
      *)         echo "'$1' cannot be extracted via extract()" ;;
    esac
  else
    echo "'$1' is not a valid file"
  fi
}

# Repoints pnpm's ambient zod hoist from zod@3 to the zod@4 copy in .pnpm/.
# Run after `pnpm install`, before `pnpm build`; a reinstall undoes it.
fix-zod-hoist() {
  local wt="${1:-$PWD}"
  local zod4
  zod4=$(ls "$wt/node_modules/.pnpm/" | grep '^zod@4' | head -1)
  zod4="${zod4%/}"
  if [[ -z "$zod4" ]]; then echo "zod@4 not found in $wt"; return 1; fi
  rm -rf "$wt/node_modules/.pnpm/node_modules/zod"
  ln -sfn "../${zod4}/node_modules/zod" "$wt/node_modules/.pnpm/node_modules/zod"
  echo "Patched zod hoist → ${zod4}"
}
