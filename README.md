# frog-message

send a text from this mac over imessage. every message goes out with 🐸 in front of it.

```
frog-message <recipient> <text>...   send a text
frog-message <recipient> -           read the text from stdin
frog-message -n ...                  dry run
frog-message --read <recipient>      last 20 messages in that conversation
frog-message --read <recipient> --after <id>   only newer than that id
frog-message --list                  saved recipients
frog-message --chats <name>          find group chat ids by name
```

recipients are names from `~/.config/frog-message/recipients` (see `recipients.example`), phone numbers, email addresses, or group chat ids.

imessage only, mac only. it drives Messages.app, so the terminal needs permission to control Messages. `--read` and `--chats` read the messages database and need full disk access.

install: `ln -s "$PWD/frog-message" ~/.local/bin/frog-message`
