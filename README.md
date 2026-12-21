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
