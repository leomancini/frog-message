# frog-messenger

send a text from this mac over imessage, whatsapp or telegram. every message goes out with 🐸 in front of it.

```
frog-messenger <recipient> <text>...   send a text
frog-messenger <recipient> -           read the text from stdin
frog-messenger -n ...                  dry run
frog-messenger --rehearse ...          whatsapp/telegram: everything except the final send
frog-messenger --read <recipient>      last 20 messages in that conversation
frog-messenger --read <recipient> --after <id>   only newer than that id
frog-messenger --list                  saved recipients
frog-messenger --read <recipient> --members      who is in that conversation
frog-messenger --chats <name>          find group chat ids by name
```

recipients are names from `~/.config/frog-messenger/recipients` (see `recipients.example`), phone numbers, email addresses, or group chat ids.

mac only. imessage goes through Messages.app, so the terminal needs permission to control Messages. `--read` and `--chats` read the messages database and need full disk access; `--read` is imessage only.

whatsapp and telegram have no scripting interface, so `channels/` drives the apps' windows through accessibility: the mac must be unlocked, the terminal needs accessibility access, and it takes over the keyboard and clipboard for a few seconds. a message is only sent if the open chat's name matches the recipient exactly and the message box was empty beforehand. build the whatsapp helper once with `channels/build.sh`.

it never sends to wechat.

install: `ln -s "$PWD/frog-messenger" ~/.local/bin/frog-messenger`

## frog-messenger responder

optional: answers chosen imessage chats through the claude api, but only when the frog is addressed. a message counts as addressed if it contains one of the trigger words (`frog`, `froggy`, 🐸 by default) or is an inline reply to one of the frog's messages.

```
frog-messenger responder start | stop        run it in the background (launchd) / stop it
frog-messenger responder off | on            kill switch for replies
frog-messenger responder status              what it's watching, replies this hour, last log lines
frog-messenger responder try <chat> <text>   show what it would say; sends nothing, saves nothing
frog-messenger responder notes [chat]        what it remembers and the reminders it holds
```

setup: `cd responder && npm install`, copy `responder/responder.example.json` to `~/.config/frog-messenger/responder.json` and list the chats (names from the recipients file), then give it claude api credentials: sign in with `ant auth login`, or put `ANTHROPIC_API_KEY=...` in `~/.config/frog-messenger/responder.env` (chmod 600).

what it can do is small on purpose. its only output is text, and the only thing done with that text is to send it back to the chat it came from. web search, if on, runs on anthropic's servers. the only tools that run on the mac are for notes and reminders, which read and write two json files per thread, and for tapbacks, which can add a reaction to a message in that chat. nothing else, apart from the grocery tool below if you turn it on. people in the chat are shown to the model by the names in the config, not by phone number. there is no reply limit for the chats in the config unless you set one (`max_replies_per_hour`, for everything or in one chat's entry). it never answers history or messages more than ten minutes old, and `frog-messenger responder off` stops replies immediately.

what people write in the chat is sent to the claude api, so only watch chats where that is fine.

### style and tapbacks

it types in all lowercase apart from acronyms, code and links, and never uses the frog emoji itself (the only frog is the prefix `frog-messenger` adds, when that is on).

give a chat a `"title"` in the config (the name messages shows for it) and the bot can also add a tapback to someone's message: heart, thumbs up, thumbs down, ha ha, exclamation or question. it can also react with any single emoji. messages only offers that through its emoji picker, whose results can't be read as text, so the helper searches the picker by the emoji's name, finds the exact emoji in the results by comparing a picture of the picker's window against the emoji drawn locally, and checks the messages database afterwards; if it can't find the emoji it sends nothing and the bot falls back to a classic tapback or words. skin tones are never chosen: an emoji that has them goes out in the tone saved in macos for it (plain if none is saved). this part needs screen recording access as well. it does this through accessibility with messages in the background, without typing or taking keyboard focus, via `channels/imessage-ax` (built by `channels/build.sh`). the process that runs the bot needs accessibility access: the terminal if you use `frog-messenger responder run`, `node` if you use `frog-messenger responder start`. set `"reactions": false` to turn it off.

replies are kept short: each message about `max_message_chars` (110) characters, and a longer answer goes out as up to `max_messages` (4) separate messages instead of one long one.

when it starts on a message it marks that conversation read (`mark_read`, on by default; `imessage-ax mark-read <conversation name>`), so if messages has "send read receipts" on, "read" shows when the bot actually picks the message up. imessage only shows read receipts in one-to-one chats, not groups.

it can attach a message to an earlier one as an inline reply (`imessage-ax reply <conversation name> <message text> <reply text>`), and is told to do that only when it would otherwise be unclear what it is answering. this goes through the bubble's context menu, with messages staying in the background; if it fails the message goes out as an ordinary one.

on every request it is told who is in the chat, by name only: members with a name under `people` in the config are listed, anyone else is only counted, and numbers and emails are never passed on. the list is read fresh each time, so a chat it is added to, or a change in members, needs no setup.

it also sees reactions other people put on messages: they appear in the transcript it reads, and a reaction on one of the bot's own messages counts as addressing it. it is told that almost all of them need nothing back, and to answer only when the reaction asks for it (a question mark, a thumbs down). `frog-messenger responder try <chat> reaction:<kind>` shows what it would do. `frog-messenger --read --json` reports, for a reaction, `reaction_kind`, `reaction_removed`, `reaction_to_id`, `reaction_to` and `reaction_to_me`.

### reacting without being asked

in a chat with `"react": true` (and a `"title"`), the bot can put a reaction on a message that was not for it, when it is not going to answer: something funny, kind or good news, the way a friend in the chat would. this works in a chat where it only speaks when named. the choice is one tiny request to `judge_model` (a reaction or nothing, no photos), and it is only made for a message near the bot: a reply to it, or within `react_window_minutes` (10) of it last speaking. `"react": "all"` drops that and considers every message, which costs a request each time new messages arrive. it puts at most `max_reactions_per_hour` (6) of these per chat. people in the chat can ask it to stop or start again (`set_reactions`), and that is kept with the thread. `responder try <chat> <text>` shows whether it would react.

### edits

in the same chats (the ones with a `"title"`), the bot can edit one of its own messages for 15 minutes after sending it, which is as long as messages allows: ask it to change or reformat something it just sent and it rewrites that message in place instead of sending another. people see it marked as edited. it can never edit anyone else's message, delete, or unsend. `"edits": false` in the config turns this off.

### a chat's own photo album

one chat can be given a folder of its own photos (for example a google drive folder synced to this mac), and only the bot in that chat can search it and send from it. add `"album": { "name": "old family photos", "path": "/path/to/the/folder" }` to that chat's entry (`path` may be a list of folders), then run `frog-messenger responder album <chat>` once. it has the model describe and tag each photo (people named in the file's name, place, date, decade, 15 to 25 tags) into `~/.config/frog-messenger/albums/<chat>/index.json`. each photo is sent to the claude api once for that.

only the index is kept on this mac. a search is a lookup in it, with no request; the photos themselves are read from the folder when the bot is shown the best matches or sends one, so the folder has to be reachable then. nothing in the folder is ever changed or deleted. run the command again after adding photos: it only does the new ones (`--redo` does all of them again). `frog-messenger responder album <chat> <words>` shows what a search finds.

people are named only from the file names: the model is told never to identify anyone from a face. a picture it finds unusable (blurred, blank, nothing in it) or private (anyone undressed) is set aside and never searched or sent. it reads jpeg, png, heic, tiff, gif, webp and the first page of a pdf; other files are left out.

home videos can be in the album as stills. `responder/video-frames.py <folder of videos> <folder for the frames>` (needs ffmpeg) reads each video once and writes one jpeg for each scene, and about one a minute inside a long scene, named for the video and the time in it. it keeps only good frames: the sharpest, calmest moment of a scene, never one that is dark, blank, static, blurred or mid-pan. the videos are only read. add the frames folder to the album's `path` and index it like any other.

### memory and reminders

each watched chat has its own folder, `~/.config/frog-messenger/threads/<chat>/`, so nothing noted in one thread is shown in another:

- `memory.json`: short notes the model chose to keep (a fact about someone, a preference, a decision). every request shows it that thread's notes; it can add one or forget one. at most 60 notes per thread, 300 characters each.
- `list.json`: the chat's shared list. anyone can ask it to add things, take them off, read the list back, or clear it; with the grocery tool on, "sort the list" sends it back in store order.
- `reminders.json`: pending reminders, one-off or repeating (daily, weekdays, weekly, monthly, yearly). ask it to remind you of something and it schedules a message to that chat; the watcher sends it when it comes due, without another api call. a reminder is sent once. if the mac was off it goes out late, unless it is more than a day late, in which case it is dropped. at most 20 pending per thread, up to a year ahead.

both are plain json you can read or edit by hand. set `"memory": false` in the config to turn the whole thing off. in a chat marked `"always": true` (a one-to-one chat) every message is answered, not only ones that address the frog. in a chat marked `"judge": true` the bot is shown every message and decides for itself whether to answer, staying quiet for most of them. to keep that cheap, a small model (`judge_model`, claude-haiku-5-5) first answers yes or no from the last `judge_context` (12) messages, and only a yes goes on to the full request; messages that name the frog skip the check. people in a judge chat can calibrate it by asking ("talk less", "jump in more", "only when we call you", "stay out of scheduling"): the bot saves a level (named, less, normal, more) and a short note in `threads/<chat>/judge.json`, and both the check and the reply follow it. at `named` no check is made at all.

### photos and links

photos in the chat, the ones the bot sent itself included, are shown to the bot (`"images": false` turns that off): the ones on the message it is answering, then the most recent others, up to `max_images`. each is converted to a jpeg with `sips` first, so heic from an iphone works. it sees still images only.

when someone shares a link and asks about it, the bot can read the page (anthropic's web fetch tool, which like web search runs on their servers). it can only open addresses that appeared in the chat or in its search results. `"web_fetch_max_uses": 0` turns it off.

### sending photos

the bot can look for a photo online and send it (`find_photos`, then `send_photo`). the search goes to [openverse](https://openverse.org) (openly licensed photos, adult content filtered out), and only the search words are sent. without a key openverse allows 10 searches a day; for more, register once (`POST https://api.openverse.org/v1/auth_tokens/register/`, then the link it emails) and put `OPENVERSE_CLIENT_ID` and `OPENVERSE_CLIENT_SECRET` in `responder.env`. the bot is shown the results before it sends anything and can only send one of them; it never supplies an address itself. photos go out through `frog-messenger <chat> --file`, from `~/Pictures/frog-messenger` (messages will not send from a temporary folder), at most `max_photos` per reply. it needs `own_account`, because a photo has no 🐸 in front of it. `"send_photos": false` turns it off.

### older messages

the bot is shown the last `context_messages` messages. beyond that it can search the chat's own history (`search_chat`: messages containing the words it gives) and read what was said since the person asking last wrote (`catch_up`, for "what did i miss"). it can also catch someone else up when asked ("frog, catch dan up"): from that person's last message, or from the beginning of the thread if they have never written. both read that one chat only, through `frog-messenger --read <chat> --search` and `--limit`. `"history": false` turns them off.

### weather

`weather` gives conditions now, the next 24 hours and the next seven days for a named place, from [open-meteo.com](https://open-meteo.com) (free, no key; fahrenheit and mph for places in the us, celsius and km/h elsewhere). only the place name is sent. there is no default place: the bot uses where a person has told that chat they live, or asks. `"weather": false` turns it off.

### nyc lookups

five optional tools, each off until set in the config, each asking one address a fixed question with nothing from the chat in it:

- `"restaurants_url"`: a [nyc-restaurant-ratings](https://github.com/leomancini/nyc-restaurant-ratings) server. the bot can look up a restaurant's health inspection grade.
- `"subway": true`: current service alerts for a line, or all of them, from the mta's public feed.
- `"bus": true`: the same for bus routes. with `"bus_alerts_url"` set to a [nyc-bus-service-alerts-api](https://github.com/leomancini/nyc-bus-service-alerts-api) server, the alerts come from there instead (and from the mta feed if that fails and `bus` is on). that server needs a key: put `BUS_ALERTS_API_KEY=...` in `~/.config/frog-messenger/responder.env`, not in the config.
- `"sky_url"`: a [nyc-sky-colors](https://nyc-sky-colors.fcc.lol) server. the bot can say what colour the sky over the city is right now.
- `"subway_arrivals": true`: the next trains at any station, by name, from [subwaynow.app](https://subwaynow.app)'s public api (unofficial, built on the mta's feeds). there is no default station: the bot uses the one a person has told that chat is theirs, or asks.

### grocery lists

set `"groceries_url"` in the config to the `/sort` address of a [trader-joes-route-builder-api](https://github.com/leomancini/trader-joes-route-builder-api) server and the bot can take a shopping list and send it back in walking order for the store, one item per line with an emoji in front of each, in the words the person used. the bot posts `{"list": "<one item per line>"}` to that address and reads back `{"items": [{"item", "section"}]}` (or plain text, one item per line); an item with no section is one the store map has no shelf for. only the list is sent: no names, numbers or anything else from the chat. `"groceries_store"` is how the bot describes the store (the route builder knows one: the trader joe's in long island city). a sorted list can be longer than a normal reply, up to `max_list_chars`. leave `groceries_url` empty and the tool is off.
