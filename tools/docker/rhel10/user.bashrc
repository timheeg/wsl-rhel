# Expand terminal history size
export HISTSIZE=99999

alias vi=vim
alias ls='ls --color'

# Assign up/down arrows to history search
bind '"\e[A": history-search-backward'
bind '"\e[B": history-search-forward'

# Hitting Tab once immediately lists all possible
# completions instead of just ringing the bell
bind 'set show-all-if-ambiguous on'
