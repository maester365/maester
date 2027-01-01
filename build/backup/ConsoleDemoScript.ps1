# The scenes of the Show-MtBackup demo, dot-sourced by Export-MtBackupConsoleDemo.ps1 (Start-Scene, Add-Frame, Send and
# Finish-Work come from there). Each Add-Frame records the screen as it is, with a caption and the key just pressed.

Start-Scene 'Browse a backup'
Add-Frame -Key 'Show-MtBackup' -Ms 3200 'Show-MtBackup opens on the latest backup: products and types, their objects, and the JSON Maester saved.'
Send RightArrow
Send DownArrow
Send DownArrow
Add-Frame -Key '↓' -Ms 2800 'Choose any object to see exactly how it was set in that backup.'

Start-Scene 'See what changed'
Send D2 '2'
Add-Frame -Key '2' -Ms 3600 'Compare two backups. Someone switched off the admin MFA policy and let a new account skip it.'
Send DownArrow
Add-Frame -Key '↓' -Ms 2600 'A break-glass account was taken out of its exclusion group.'
Send DownArrow
Send DownArrow
Add-Frame -Key '↓' -Ms 2600 'And a named location was deleted.'
Send UpArrow; Send UpArrow; Send UpArrow

Start-Scene 'Choose what goes back'
Send P 'p'
Add-Frame -Key 'p' -Ms 2600 'p chooses only some properties of an object. The rest stay as the tenant has them.'
Send Spacebar ' '
Send DownArrow
Send Spacebar ' '
Add-Frame -Key 'Space' -Ms 2200 'Tick the properties to put back.'
Send Enter "`r"
Send DownArrow
Send Spacebar ' '
Send DownArrow
Send DownArrow
Send Spacebar ' '
Add-Frame -Key 'Space' -Ms 2800 'Space marks whole objects: the group and the deleted location.'

Start-Scene 'Plan and restore'
Send R 'r'
Add-Frame -Key 'r' -Ms 3000 'r shows what goes back, to which backup, in which tenant. Nothing is written yet.'
Send Enter "`r" -Later
Add-Frame -Key 'Enter' -Ms 1400 'Maester reads the tenant to plan the restore.'
Finish-Work
Add-Frame -Ms 4200 'The plan: each step, what it changes and the permissions it needs.'
Send Enter "`r"
Add-Frame -Key 'Enter' -Ms 2400 'Enter, then y, writes to the tenant.'
Send Y 'y' -Later
Add-Frame -Key 'y' -Ms 1400 'Restoring.'
Finish-Work
Add-Frame -Ms 4200 'Each object is read back until it matches the backup.'

Start-Scene 'AI prompt for the rest'
Send Escape
Send UpArrow
Send Spacebar ' '
Send R 'r'
Add-Frame -Key 'Space r' -Ms 3000 'No restore recipe for a type yet? Maester says so before it plans anything.'
Send A 'a'
Add-Frame -Key 'a' -Ms 5000 'a writes a prompt for your AI coding agent: the backup, the object and what to put back. It is copied to the clipboard.'
