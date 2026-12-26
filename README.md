# CopyLO (Copy Last Output)

Press **F9** or **Alt+Z** in Windows Terminal to copy everything the last command printed. There is no dragging to select, and the command does not run again.

It works in cmd, Windows PowerShell 5.1 and PowerShell 7. You need Windows Terminal 1.21 or newer.



https://github.com/user-attachments/assets/b550d922-9ca8-4afe-81d3-7789cd6b2c8d


It does not add the keys to other terminals, such as the one built into VS Code. VS Code has its own command for this, **Terminal: Copy Last Command Output**, which you can bind to a key.

## Install

1. Download this repo (**Code > Download ZIP**) and extract it.
2. Double-click `install.cmd`. It doesn't need admin rights. Windows may warn you because the file came from the internet.
3. Close all Windows Terminal windows and open it again.

If you add PowerShell 7 later, run `install.cmd` again. Running it twice is safe.

## Use

Run a command, wait for the prompt to come back, press F9 or Alt+Z, and paste.

- Only output printed after installing and reopening Terminal can be copied this way.
- In cmd, F9 normally picks a command from history by number. Terminal now takes that key first.

## Change the keys

In Windows Terminal, open Settings, then **Open JSON file**. Under `"keybindings"`, find the lines with `"id": "User.copyLastOutput"` and change `"keys"`, for example to `"ctrl+shift+o"`.

If F9 or Alt+Z was already in use, the installer leaves it alone and tells you. Running `install.cmd` again adds F9 and Alt+Z back if they are free.

## What it modifies

- **Windows Terminal `settings.json`**: adds one action, its two keys, and `"autoMarkPrompts": true` in the profile defaults. A backup is saved next to it first, with a name ending in `.bak`.
- **Your PowerShell profiles** (5.1, and 7 if installed): adds a block between `# >>> CopyLO >>>` and `# <<< CopyLO <<<`. It wraps your current prompt and does not replace it. Keep it below anything else that sets the prompt.
- **Your user `PROMPT` variable**: adds invisible marks around the cmd prompt. If you save the output of a batch file that has echo on, those marks show up in it.
- **`%LOCALAPPDATA%\CopyLO\state.json`**: remembers what to put back on uninstall.
- **Execution policy**: only if Windows PowerShell blocks all scripts, and only after asking you.

The marks are standard [shell integration](https://learn.microsoft.com/windows/terminal/tutorials/shell-integration) sequences that tell Terminal where output starts and ends.

## Uninstall

Double-click `uninstall.cmd`, then reopen Windows Terminal. It removes the shortcut, the profile block and the `PROMPT` marks, and keeps your other settings. The `.bak` files stay, and so does the execution policy if you changed it.
