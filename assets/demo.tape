# VHS tape for recording assets/demo.gif
# Usage: vhs assets/demo.tape

Output assets/demo.gif

Set Shell "zsh"
Set FontFamily "Maple Mono"
Set FontSize 15
Set Width 1380
Set Height 780
Set Padding 8
Set Theme "Catppuccin Mocha"
Set Framerate 24
Set TypingSpeed 40ms

Hide
Type "nvim --cmd 'set rtp+=.' -c 'ApiBox'"
Enter
Sleep 1.2s
Show

# 1. Show initial 4-pane TUI & send GET request
Sleep 1.2s
Ctrl+S
Sleep 1.8s

# 2. Jump to Request pane (3), toggle query param off & on to show URL two-way sync
Type "3"
Sleep 500ms
Space
Sleep 1.0s
Space
Sleep 900ms

# 3. Jump to Sidebar (1), select POST request
Type "1"
Sleep 400ms
Type "jj"
Sleep 400ms
Enter
Sleep 800ms

# 4. Jump to Request pane (3), cycle tabs: Headers -> Auth -> Body:json
Type "3"
Sleep 400ms
Type "]"
Sleep 700ms
Type "]"
Sleep 700ms
Type "]"
Sleep 1.0s

# 5. Send POST request
Ctrl+S
Sleep 1.8s

# 6. Jump to Response pane (4), inspect Headers & Sent tabs, then fullscreen zoom Body
Type "4"
Sleep 500ms
Type "]"
Sleep 1.0s
Type "]]"
Sleep 1.1s
Type "]"
Sleep 600ms
Type "z"
Sleep 1.4s
Type "z"
Sleep 700ms

# 7. Switch environment via <C-e> & preview URL variables with K
Ctrl+E
Sleep 900ms
Type "2"
Sleep 900ms
Type "2"
Sleep 500ms
Type "K"
Sleep 1.6s
Type "q"
Sleep 1.2s

Hide
Type "q"
Sleep 300ms
Type ":qa!"
Enter
Sleep 200ms
