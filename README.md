# frog-message

send a text from this mac over imessage, whatsapp or telegram. every message goes out with 🐸 in front of it.

```
frog-message <recipient> <text>...   send a text
frog-message <recipient> -           read the text from stdin
frog-message -n ...                  dry run
frog-message --rehearse ...          whatsapp/telegram: everything except the final send
frog-message --read <recipient>      last 20 messages in that conversation
frog-message --read <recipient> --after <id>   only newer than that id
frog-message --list                  saved recipients
frog-message --chats <name>          find group chat ids by name
```

recipients are names from `~/.config/frog-message/recipients` (see `recipients.example`), phone numbers, email addresses, or group chat ids.

mac only. imessage goes through Messages.app, so the terminal needs permission to control Messages. `--read` and `--chats` read the messages database and need full disk access; `--read` is imessage only.

whatsapp and telegram have no scripting interface, so `channels/` drives the apps' windows through accessibility: the mac must be unlocked, the terminal needs accessibility access, and it takes over the keyboard and clipboard for a few seconds. a message is only sent if the open chat's name matches the recipient exactly and the message box was empty beforehand. build the whatsapp helper once with `channels/build.sh`.

it never sends to wechat.

install: `ln -s "$PWD/frog-message" ~/.local/bin/frog-message`

## frog-responder

optional: answers chosen imessage chats through the claude api, but only when the frog is addressed. a message counts as addressed if it contains one of the trigger words (`frog`, `froggy`, `claude`, 🐸 by default) or is an inline reply to one of the frog's messages.

```
frog-responder start | stop        run it in the background (launchd) / stop it
frog-responder off | on            kill switch for replies
frog-responder status              what it's watching, replies this hour, last log lines
frog-responder try <chat> <text>   show what it would say; sends nothing
```

setup: `cd responder && npm install`, copy `responder/responder.example.json` to `~/.config/frog-message/responder.json` and list the chats (names from the recipients file), then give it claude api credentials: sign in with `ant auth login`, or put `ANTHROPIC_API_KEY=...` in `~/.config/frog-message/responder.env` (chmod 600).

what it can do is small on purpose. the model gets no tools that run on the mac: its only output is text, and the only thing done with that text is to send it back to the chat it came from. web search, if on, runs on anthropic's servers. people in the chat are shown to the model by the names in the config, not by phone number. there is a reply limit per hour, it never answers history or messages more than ten minutes old, and `frog-responder off` stops replies immediately.

what people write in the chat is sent to the claude api, so only watch chats where that is fine.
