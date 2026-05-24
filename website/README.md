# Cormac Website

This is a static website for Cormac. Open `index.html` directly, or serve the
folder with any local static server.

The product screenshot in `assets/cormac-workspace.png` was generated with the
app screenshot harness and a predefined workspace state:

```sh
/usr/bin/env \
  ZDOTDIR=/Users/terhechte/Developer/Swift/Cormac/website/demo-zdotdir \
  SHELL=/bin/zsh \
  ./Build/Cormac.app/Contents/MacOS/Cormac \
  --state /Users/terhechte/Developer/Swift/Cormac/website/assets/cormac-demo-state.json \
  --output /Users/terhechte/Developer/Swift/Cormac/website/assets/cormac-workspace.png
```

The demo zsh hook only prints a harmless `ls -la` listing for the screenshot.
