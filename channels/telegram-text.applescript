-- sends ONE TEXT MESSAGE to a telegram chat by driving Telegram.app.
-- usage: osascript telegram-text.applescript <send|dry|title> <phone> <expected chat title> <text>
-- the chat is opened by phone number, and nothing is typed unless the open
-- chat's header matches the expected title exactly and the message box is
-- empty. "dry" does everything except the final send, then clears the box.
-- "title" just opens the chat and reports its header.

on run {mode, phone, expectedTitle, body}
  do shell script "open " & quoted form of ("tg://resolve?phone=" & phone)
  tell application "Telegram" to activate

  set title to ""
  repeat 20 times
    delay 0.5
    set title to my chatTitle()
    if mode is "title" and title is not "" then return title
    if title is expectedTitle then exit repeat
  end repeat
  if mode is "title" then return title
  if title is not expectedTitle then error "telegram: expected chat \"" & expectedTitle & "\" but found \"" & title & "\". nothing sent."

  if my boxValue() is not "" then error "telegram: there's an unsent draft in this chat (or no message box). clear it first. nothing sent."

  set savedClipboard to ""
  try
    set savedClipboard to (the clipboard as text)
  end try
  set the clipboard to body
  delay 0.3
  tell application "Telegram" to activate
  delay 0.4
  if my chatTitle() is not expectedTitle then error "telegram: chat changed before typing. nothing sent."
  tell application "System Events"
    -- keystrokes go to whichever app is in front, so check it really is telegram
    if (name of first process whose frontmost is true) is not "Telegram" then error "telegram: another app is in front (is the screen locked?). nothing sent."
    keystroke "v" using command down
  end tell

  -- the box must now hold exactly the message, nothing more or less
  set landed to false
  repeat 10 times
    delay 0.4
    if my boxValue() is body then
      set landed to true
      exit repeat
    end if
  end repeat
  if not landed then
    set got to my boxValue()
    my clearBox()
    try
      set the clipboard to savedClipboard
    end try
    error "telegram: the message box didn't end up holding the message (it held \"" & got & "\"). nothing sent."
  end if

  if my chatTitle() is not expectedTitle then
    my clearBox()
    error "telegram: chat changed before sending. nothing sent."
  end if
  if mode is "send" then
    tell application "System Events"
      if (name of first process whose frontmost is true) is not "Telegram" then error "telegram: another app came to the front. the message is left unsent in the box."
      key code 36
    end tell
    repeat 10 times
      delay 0.4
      if my boxValue() is "" then exit repeat
    end repeat
    if my boxValue() is not "" then error "telegram: pressed return but the message is still in the box. check the app."
  else
    my clearBox()
    if my boxValue() is not "" then error "telegram: rehearsal left text in the message box. clear it in the app."
  end if

  try
    set the clipboard to savedClipboard
  end try
  return "ok"
end run

-- the open chat's name: the first button after the sidebar's tab bar
on chatTitle()
  tell application "System Events" to tell process "Telegram"
    try
      set els to entire contents of window 1
      set pastTabs to false
      repeat with e in els
        try
          set r to role of e
          if r is "AXTabGroup" then
            set pastTabs to true
          else if pastTabs and r is "AXButton" then
            return (description of e) as text
          end if
        end try
      end repeat
    end try
  end tell
  return ""
end chatTitle

-- the message box's contents; "?" if the box isn't there
on boxValue()
  tell application "System Events" to tell process "Telegram"
    try
      set els to entire contents of window 1
      repeat with e in els
        try
          if role of e is "AXTextArea" and (description of e as text) is "Write a message..." then
            set v to value of e
            if v is missing value then return ""
            return v as text
          end if
        end try
      end repeat
    end try
  end tell
  return "?"
end boxValue

on clearBox()
  tell application "Telegram" to activate
  delay 0.3
  tell application "System Events"
    if (name of first process whose frontmost is true) is "Telegram" then
      keystroke "a" using command down
      delay 0.2
      key code 51
    end if
  end tell
  delay 0.5
end clearBox
