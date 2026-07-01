if [[ -o interactive ]]; then
  print -P "%F{cyan}cormac-demo%f %F{green}%~%f %F{yellow}$%f ls -la | sed -n '1,12p'"
  command ls -la | command sed -n '1,12p'
  print
  print -P "%F{magenta}agent-card%f %F{yellow}$%f /bin/zsh -lc 'ls -la'"
  print "ready for review"
fi
