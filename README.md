# Social Toast Management

A mod for [Dungeon Rampage Haxe](https://github.com/Tutez64/Dungeon-Rampage-Haxe), made from [DRH-Mods-Template](https://github.com/Tutez64/DRH-Mods-Template).

<!-- drh:show -->
The friend online/offline and joined/left dungeon toasts, your way:

- Put them where you want (Move toasts, then drag the sample); pick their size, transparency and time on screen.
- The hero's picture (an option), the player's picture, then the name over the status.
- Joined/online in green, left/offline in red, with a FRIEND or RANDOM tag in dungeons.
- Joined/left for every player who comes or goes after you, not only friends.
- One at a time, like the game's own: the next waits its turn.
- Turn off online/offline, or joined/left for everyone, friends only or randoms only.
- They never take a click: a button under a toast still works.

Display only: the game still writes each one in the chat log. With Popup Hider, its Friends on/off and Players join/left options hide these toasts too.
<!-- /drh:show -->

## For other mods

Another mod can ask this one not to show some toasts, through the game's `eventManager`. It sends `social_toast_management:hide` as an `openfl.events.DataEvent` whose `data` lists the kinds, comma-separated: `friends` (online/offline), `joins` (joined/left), or nothing for none. This mod sends `social_toast_management:ready` when it starts, so a mod that started first can send its list again. Popup Hider uses it. These names and this format stay the same in later versions.

## Changelog

### 1.1.0

- Popup Hider's Friends on/off and Players join/left options now reach these toasts through an event this mod listens to, instead of Popup Hider looking for them on screen.
- Updated for DRH 21 and API 1.7.1.

### 1.0.0

- First release.
