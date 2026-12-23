// imessage-ax: adds a tapback to a message in Messages.app through accessibility.
//   imessage-ax react <conversation name> <message text> <reaction>
//   imessage-ax clear-draft
//   imessage-ax request-access
//   imessage-ax reply <conversation name> <message text> <reply text>     an inline reply attached to that message
//   imessage-ax mark-read <conversation name>
//   imessage-ax edit <conversation name> <message text> <new text>        changes one of my own messages (messages allows it for 15 minutes after sending)
// <conversation name> is the name Messages shows for the chat (a group's name, or
// a person's name). <message text> is the start of the message to react to; the
// newest message from someone else that matches is used. <reaction> is one of:
// heart, thumbs-up, thumbs-down, haha, exclamation, question, or any single emoji.
// it works with Messages in the background. the six classic tapbacks are one
// accessibility action. an emoji goes through messages' own emoji picker: words
// from the emoji's name are typed into the picker's search (key events sent to
// messages only, never to whatever app is in front), the exact emoji is found
// in the results by image comparison (needs screen recording access), and the
// messages database is checked afterwards. if a different emoji landed anyway,
// it is taken off again and the command fails. the only things it will do to a message are add or remove a tapback,
// reply to it, or (my own messages only) edit its text. it never deletes or unsends.
import AppKit
import ApplicationServices

func attr(_ e: AXUIElement, _ n: String) -> AnyObject? { var v: AnyObject?; return AXUIElementCopyAttributeValue(e, n as CFString, &v) == .success ? v : nil }
func clean(_ s: String) -> String {
  let stripped = String(s.unicodeScalars.filter { !((0x200E...0x200F).contains($0.value) || (0x202A...0x202E).contains($0.value) || (0x2066...0x2069).contains($0.value) || $0.value == 0xFFFC) })
  return stripped.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" || $0 == "\u{00A0}" }).joined(separator: " ")
}
func s(_ e: AXUIElement, _ n: String) -> String { clean((attr(e, n) as? String) ?? "") }
func actions(_ e: AXUIElement) -> [String] { var a: CFArray?; AXUIElementCopyActionNames(e, &a); return (a as? [String]) ?? [] }
func die(_ m: String, _ code: Int32 = 1) -> Never { FileHandle.standardError.write("imessage-ax: \(m)\n".data(using: .utf8)!); exit(code) }

let REACTIONS = ["heart": "Heart", "thumbs-up": "Thumbs up", "thumbs-down": "Thumbs down", "haha": "Ha ha!", "exclamation": "Exclamation mark", "question": "Question mark"]

guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MobileSMS").first else { die("messages isn't running", 2) }
let root = AXUIElementCreateApplication(app.processIdentifier)
func window() -> AXUIElement {
  // the main window; the emoji picker can add small windows of its own in front of it
  let ws = attr(root, kAXWindowsAttribute) as? [AXUIElement] ?? []
  guard let w = ws.first(where: { s($0, "AXIdentifier") == "SceneWindow" }) ?? ws.first else { die("messages has no window (or this program lacks accessibility access)", 2) }
  return w
}
func all(_ from: AXUIElement) -> [AXUIElement] {
  var out: [AXUIElement] = []
  func walk(_ e: AXUIElement, _ d: Int) { out.append(e); if d < 40, let k = attr(e, kAXChildrenAttribute) as? [AXUIElement] { for c in k { walk(c, d + 1) } } }
  walk(from, 0); return out
}
func first(_ els: [AXUIElement], id: String) -> AXUIElement? { els.first { s($0, "AXIdentifier") == id } }

let a = CommandLine.arguments
if a.count == 2 && a[1] == "request-access" {      // asks macos for the two permissions, on behalf of whatever program runs this
  let ax = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
  let screen = CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess()
  print("accessibility: \(ax ? "granted" : "not granted")  screen recording: \(screen ? "granted" : "not granted")"); exit(ax && screen ? 0 : 1)
}
if a.count == 2 && a[1] == "clear-draft" {
  guard let box = first(all(window()), id: "messageBodyField") else { die("no message box") }
  exit(AXUIElementSetAttributeValue(box, kAXValueAttribute as CFString, "" as CFString) == .success ? 0 : 3)
}
if a.count == 3 && a[1] == "mark-read" {
  // marks a conversation read from its row in the list, without opening it or bringing messages forward.
  // if read receipts are on for that conversation, this is the moment the other person sees "read"
  guard let list = first(all(window()), id: "ConversationList") else { die("no conversation list") }
  let name = clean(a[2])
  guard let row = all(list).first(where: { let d = s($0, kAXDescriptionAttribute); return d == name || d.hasPrefix(name + ", ") }) else { die("no conversation called \"\(name)\" in the list", 4) }
  guard let act = actions(row).first(where: { $0.hasPrefix("Name:Mark as Read\n") }) else { print("already read"); exit(0) }
  exit(AXUIElementPerformAction(row, act as CFString) == .success ? 0 : 3)
}
guard a.count == 5, ["react", "reply", "edit"].contains(a[1]) else { die("usage: imessage-ax react <conversation name> <message text> <reaction>\n       imessage-ax reply <conversation name> <message text> <reply text>\n       imessage-ax edit <conversation name> <message text> <new text>", 2) }
let replying = a[1] == "reply", editing = a[1] == "edit"
let conversation = clean(a[2]), wanted = clean(a[3])
// an emoji without its skin tone. skin tones are never chosen here: the picker uses the tone saved in macos for that emoji
func plain(_ s: String) -> String { String(String.UnicodeScalarView(s.unicodeScalars.filter { $0.value != 0xFE0F && !(0x1F3FB...0x1F3FF).contains($0.value) })) }
func bare(_ s: String) -> String { String(String.UnicodeScalarView(s.unicodeScalars.filter { $0.value != 0xFE0F })) }
let isEmoji = !replying && !editing && REACTIONS[a[4]] == nil
if isEmoji {
  guard a[4].count == 1, let f = a[4].unicodeScalars.first, f.properties.isEmoji, f.value > 0xFF || a[4].unicodeScalars.count > 1
  else { die("unknown reaction \(a[4]). one of: \(REACTIONS.keys.sorted().joined(separator: ", ")), or a single emoji", 2) }
}
let actionName = REACTIONS[a[4]] ?? a[4]
guard !wanted.isEmpty else { die("no message text given") }

// one reaction at a time: two runs driving the same messages window would trip over
// each other. the lock is held until this process exits, however it exits.
let lockPath = NSHomeDirectory() + "/Library/Caches/frog-messenger-imessage-ax.lock"
let lockFd = open(lockPath, O_CREAT | O_RDWR, 0o600)
if lockFd >= 0 {
  var got = false
  for _ in 0..<180 { if flock(lockFd, LOCK_EX | LOCK_NB) == 0 { got = true; break }; usleep(250_000) }   // wait up to 45 seconds
  guard got else { die("another reaction is still in progress. nothing done.", 6) }
}

// open the conversation if it isn't the one showing. pressing its row in the
// list does nothing over accessibility, so open a link to the message itself,
// in the background: messages switches to that conversation without coming forward.
func sql(_ q: String) -> String {
  let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
  p.arguments = ["file:\(NSHomeDirectory())/Library/Messages/chat.db?mode=ro", q]
  let out = Pipe(); p.standardOutput = out; p.standardError = Pipe()
  do { try p.run() } catch { return "" }
  let d = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
  return (String(data: d, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
}
if s(window(), kAXTitleAttribute) != conversation {
  var guid = ""
  if let id = Int(ProcessInfo.processInfo.environment["IMESSAGE_AX_MESSAGE_ID"] ?? "") { guid = sql("select guid from message where ROWID = \(id)") }
  if guid.isEmpty {   // no id given: the newest message in a chat with that name
    let name = conversation.replacingOccurrences(of: "'", with: "''")
    guid = sql("select m.guid from message m join chat_message_join j on j.message_id = m.ROWID join chat c on c.ROWID = j.chat_id where c.display_name = '\(name)' and m.associated_message_type = 0 order by m.ROWID desc limit 1")
  }
  guard guid.range(of: "^[0-9A-Fa-f-]{36}$", options: .regularExpression) != nil else { die("couldn't open the conversation \"\(conversation)\" (no message to open it by)") }
  let o = Process(); o.executableURL = URL(fileURLWithPath: "/usr/bin/open"); o.arguments = ["-g", "sms://open?message-guid=\(guid)"]
  try? o.run(); o.waitUntilExit()
  var ok = false
  for _ in 0..<32 { usleep(250_000); if s(window(), kAXTitleAttribute) == conversation { ok = true; break } }
  guard ok else { die("couldn't open the conversation \"\(conversation)\"") }
  usleep(800_000)
}

// a tapback picker left open (by a person or an earlier run) hides the messages.
// escape, sent to messages only, closes one layer at a time.
let pid = app.processIdentifier
func post(_ make: (Bool) -> CGEvent?) { for down in [true, false] { make(down)?.postToPid(pid); usleep(35_000) } }
func key(_ code: CGKeyCode) { post { CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: $0) } }
func extraWindows() -> [AXUIElement] { (attr(root, kAXWindowsAttribute) as? [AXUIElement] ?? []).filter { s($0, "AXIdentifier") != "SceneWindow" } }
func overlayOpen() -> Bool { !extraWindows().isEmpty || all(window()).contains { s($0, kAXRoleAttribute) == "AXPopover" || s($0, "AXIdentifier") == "TapbackPickerCollectionView" } }
func closeOverlays() { for _ in 0..<5 { if !overlayOpen() { return }; key(53); usleep(600_000) } }
closeOverlays()
func button(_ name: String) -> AXUIElement? { all(window()).first { s($0, kAXRoleAttribute) == "AXButton" && s($0, kAXDescriptionAttribute) == name } }
if let b = button("Cancel edit") { AXUIElementPerformAction(b, kAXPressAction as CFString); usleep(600_000) }   // an edit left open
if let b = all(window()).first(where: { s($0, kAXRoleAttribute) == "AXButton" && s($0, kAXDescriptionAttribute) == "Dismiss replies" }) { AXUIElementPerformAction(b, kAXPressAction as CFString); usleep(600_000) }   // a reply view left open hides the other messages

// the newest bubble from someone else (for an edit: of my own) whose text starts with the wanted text
// a message that has just arrived takes a few seconds to show up in a messages
// window that is in the background, so keep looking for a while
let wantKey = String(wanted.prefix(60))
func lookForBubble() -> AXUIElement? {
  guard let t = first(all(window()), id: "TranscriptCollectionView") else { return nil }
  return all(t).filter { ["Sticker", "BigEmojiIdentifier"].contains(s($0, "AXIdentifier")) }.last(where: { let d = s($0, kAXDescriptionAttribute); return d.hasPrefix("Your ") == editing && d.contains(", " + wantKey) })
}
// only bubbles on screen exist for accessibility, and the transcript doesn't always follow
// new messages (after an inline reply it stays where it was), so go to the bottom first
func scrollToBottom() {
  guard let t = first(all(window()), id: "TranscriptCollectionView") else { return }
  for _ in 0..<4 { AXUIElementPerformAction(t, "AXScrollDownByPage" as CFString); usleep(150_000) }
}
var found: AXUIElement?
for i in 0..<24 { if i % 4 == 0 { scrollToBottom() }; found = lookForBubble(); if found != nil { break }; usleep(500_000) }
guard let bubble = found else { die("couldn't find that message on screen") }

if editing {
  // the bubble's own "Edit" action opens a text field holding the message, with "Send edit" and
  // "Cancel edit" buttons. it works with messages in the background. messages only offers it on
  // my own messages, for 15 minutes after they were sent
  let text = a[4].trimmingCharacters(in: .whitespacesAndNewlines)
  guard !text.isEmpty else { die("no new text given") }
  guard s(window(), kAXTitleAttribute) == conversation else { die("the conversation changed. nothing done.") }
  guard let act = actions(bubble).first(where: { $0.hasPrefix("Name:Edit\n") }) else { die("that message can't be edited (too old, or not an imessage)", 4) }
  let row = Int(ProcessInfo.processInfo.environment["IMESSAGE_AX_MESSAGE_ID"] ?? "") ?? 0
  let stamp = row > 0 ? sql("select date_edited from message where ROWID=\(row)") : ""
  func cancel() { if let b = button("Cancel edit") { AXUIElementPerformAction(b, kAXPressAction as CFString) } else { key(53) } }
  AXUIElementPerformAction(bubble, act as CFString)
  // the edit field is the text field that now holds the message
  var field: AXUIElement?
  for _ in 0..<20 { usleep(200_000); field = all(window()).first { s($0, kAXRoleAttribute) == "AXTextField" && s($0, "AXIdentifier") != "messageBodyField" && s($0, kAXValueAttribute).hasPrefix(wantKey) }; if field != nil { break } }
  guard let field, button("Send edit") != nil else { cancel(); die("the edit box didn't open", 3) }
  guard AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, text as CFString) == .success else { cancel(); die("couldn't fill in the edit", 3) }
  usleep(400_000)
  guard s(field, kAXValueAttribute) == clean(text), let send = button("Send edit") else { cancel(); die("the edit box didn't take the text. nothing changed.", 3) }
  AXUIElementPerformAction(send, kAXPressAction as CFString)
  var done = false
  for _ in 0..<24 { usleep(250_000); if row > 0 ? sql("select date_edited from message where ROWID=\(row)") != stamp : button("Send edit") == nil { done = true; break } }
  if button("Cancel edit") != nil { cancel() }
  guard done else { die("the edit doesn't show as saved", 5) }
  print("ok"); exit(0)
}
if replying {
  // an inline reply. the "Reply…" action on the bubble does nothing while messages is in the
  // background, but the same item in the bubble's context menu works. the menu is on screen
  // only until the item is found, then the reply view opens with its own message box.
  func replyView() -> Bool { all(window()).contains { s($0, kAXDescriptionAttribute) == "Reply transcript" } }
  func dismiss() { if let b = all(window()).first(where: { s($0, kAXRoleAttribute) == "AXButton" && s($0, kAXDescriptionAttribute) == "Dismiss replies" }) { AXUIElementPerformAction(b, kAXPressAction as CFString) } }
  let text = a[4].trimmingCharacters(in: .whitespacesAndNewlines)
  guard !text.isEmpty else { die("no reply text given") }
  let target = sql("select guid from message where ROWID=\(Int(ProcessInfo.processInfo.environment["IMESSAGE_AX_MESSAGE_ID"] ?? "") ?? 0)")
  let before = Int(sql("select coalesce(max(ROWID),0) from message")) ?? 0
  AXUIElementPerformAction(bubble, "AXShowMenu" as CFString)
  var item: AXUIElement?
  for _ in 0..<20 { usleep(100_000); item = all(root).first { s($0, kAXRoleAttribute) == "AXMenuItem" && s($0, kAXTitleAttribute) == "Reply…" }; if item != nil { break } }
  guard let item = item else { key(53); die("the reply item never appeared", 3) }
  AXUIElementPerformAction(item, kAXPressAction as CFString)
  var open = false
  for _ in 0..<30 { usleep(100_000); if replyView() { open = true; break } }
  guard open else { key(53); die("the reply view didn't open", 3) }
  guard let box = first(all(window()), id: "messageBodyField"),
        AXUIElementSetAttributeValue(box, kAXValueAttribute as CFString, text as CFString) == .success else { dismiss(); die("couldn't fill in the reply", 3) }
  AXUIElementSetAttributeValue(box, kAXFocusedAttribute as CFString, kCFBooleanTrue)
  usleep(400_000)
  guard replyView(), s(box, kAXValueAttribute) == clean(text) else { AXUIElementSetAttributeValue(box, kAXValueAttribute as CFString, "" as CFString); dismiss(); die("the reply box didn't take the text. nothing sent.", 3) }
  key(36)
  // sent means a new message of ours that hangs off the target
  var sent = false
  for _ in 0..<40 { usleep(250_000); if sql("select count(*) from message where ROWID>\(before) and is_from_me=1 and thread_originator_guid\(target.isEmpty ? " is not null" : "='\(target)'")") != "0" { sent = true; break } }
  if !sent { AXUIElementSetAttributeValue(box, kAXValueAttribute as CFString, "" as CFString) }
  dismiss()
  usleep(600_000); scrollToBottom()      // closing the reply view leaves the transcript where it was; later messages would be off screen
  guard sent else { die("the reply doesn't show as sent", 5) }
  print("ok"); exit(0)
}
guard s(window(), kAXTitleAttribute) == conversation else { die("the conversation changed. nothing done.") }
func action(_ e: AXUIElement, _ name: String) -> String? { actions(e).first { bare($0).hasPrefix("Name:\(bare(name))\n") } }

if !isEmoji {
  guard let act = action(bubble, actionName) else { die("that message doesn't offer the \(a[4]) tapback") }
  let r = AXUIElementPerformAction(bubble, act as CFString)
  if r != .success { die("the tapback action failed (\(r.rawValue))", 3) }
  print("ok"); exit(0)
}

// ---- any emoji ----
// my newest emoji tapback: "rowid|emoji"
func lastEmojiTapback() -> (Int, String) {
  let parts = sql("select ROWID, associated_message_emoji from message where is_from_me = 1 and associated_message_type = 2006 order by ROWID desc limit 1").split(separator: "|", maxSplits: 1).map(String.init)
  return parts.count == 2 ? (Int(parts[0]) ?? 0, parts[1]) : (0, "")
}
func find(_ pred: (AXUIElement) -> Bool) -> AXUIElement? { all(window()).first(where: pred) }
func popover() -> AXUIElement? { find { s($0, kAXRoleAttribute) == "AXPopover" } }
func typeText(_ str: String) { for ch in str { let u = Array(String(ch).utf16); post { let e = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: $0); e?.keyboardSetUnicodeString(stringLength: u.count, unicodeString: u); return e }; usleep(40_000) } }
func currentBubble() -> AXUIElement? {
  guard let t = first(all(window()), id: "TranscriptCollectionView") else { return nil }
  return all(t).filter { ["Sticker", "BigEmojiIdentifier"].contains(s($0, "AXIdentifier")) }.last(where: { let d = s($0, kAXDescriptionAttribute); return !d.hasPrefix("Your ") && d.contains(", " + wantKey) })
}

let before = lastEmojiTapback().0
let base = plain(a[4])
// an emoji messages already offers on the bubble (recently used) is one action
if let act = action(bubble, base) {
  if AXUIElementPerformAction(bubble, act as CFString) != .success { die("the tapback action failed", 3) }
} else {
  // otherwise find it in messages' emoji picker. the picker only searches by
  // words, its results can't be read as text, and their order depends on what
  // was used recently. so: search by the words of the emoji's name, take a
  // picture of the results (the picker's own window only), find the exact
  // emoji in the grid by comparing against the emoji drawn here, and move the
  // selection to that cell. nothing is chosen unless the emoji was found.
  guard CGPreflightScreenCaptureAccess() else { die("emoji tapbacks need screen recording access for the program running this (to see the emoji picker)", 5) }
  let name = (String(a[4].unicodeScalars.first!).applyingTransform(.toUnicodeName, reverse: false) ?? "")
    .replacingOccurrences(of: "\\N{", with: "").replacingOccurrences(of: "}", with: "").lowercased()
  let dull: Set<String> = ["with", "of", "the", "and", "face", "sign", "symbol", "person", "mark", "on", "in", "a"]
  var terms: [String] = []
  if let t = ProcessInfo.processInfo.environment["IMESSAGE_AX_SEARCH"] { terms = [t] }
  else {
    terms = [name] + name.split(separator: " ").map(String.init).filter { !dull.contains($0) && $0.count > 2 }.sorted { $0.count > $1.count }
    var seen = Set<String>(); terms = terms.filter { !$0.isEmpty && seen.insert($0).inserted }
  }
  guard !terms.isEmpty else { die("no name to search for that emoji") }
  guard let open = action(bubble, "Add Emoji as Tapback") else { die("that message doesn't offer emoji tapbacks") }
  AXUIElementPerformAction(bubble, open as CFString)
  var pop: AXUIElement?
  for _ in 0..<16 { usleep(250_000); pop = popover(); if pop != nil { break } }
  guard let pop, let field = all(pop).first(where: { s($0, kAXRoleAttribute) == "AXTextField" }),
        let table = all(pop).first(where: { s($0, kAXRoleAttribute) == "AXTable" }) else { closeOverlays(); die("the emoji picker didn't open") }

  // where the target sits in the visible results, as (row, column), or nil
  func locate() -> (Int, Int)? {
    var pos = CGPoint.zero, size = CGSize.zero
    guard let pv = attr(table, kAXPositionAttribute), let sv = attr(table, kAXSizeAttribute) else { return nil }
    AXValueGetValue(pv as! AXValue, .cgPoint, &pos); AXValueGetValue(sv as! AXValue, .cgSize, &size)
    let rect = CGRect(origin: pos, size: size)
    var wid: CGWindowID = 0, area = CGFloat.greatestFiniteMagnitude
    for wi in (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []) where (wi["kCGWindowOwnerPID"] as? Int32) == pid {
      guard let bd = wi["kCGWindowBounds"], let b = CGRect(dictionaryRepresentation: bd as! CFDictionary), let n = wi["kCGWindowNumber"] as? CGWindowID else { continue }
      // the smallest window over the results (the list can be taller than the picker: only the visible part is captured)
      if b.intersects(rect), b.width * b.height < area { area = b.width * b.height; wid = n }
    }
    // the window capture call is hidden from swift in current sdks but still present
    typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
    guard wid != 0, let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"),
          let img = unsafeBitCast(sym, to: Capture.self)(rect, 1 << 3, wid, 1)?.takeRetainedValue() else { return nil }
    let W = Int(size.width), H = Int(size.height), box = 40
    guard W > box, H > box else { return nil }
    func bitmap(_ w: Int, _ h: Int, _ draw: (CGContext) -> Void) -> [UInt8] {
      var buf = [UInt8](repeating: 0, count: w * h * 4)
      buf.withUnsafeMutableBytes { raw in
        if let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) { draw(ctx) }
      }
      return buf
    }
    let shot = bitmap(W, H) { $0.interpolationQuality = .high; $0.draw(img, in: CGRect(x: 0, y: 0, width: W, height: H)) }   // one pixel per point
    var bestScore = Double.greatestFiniteMagnitude, bx = 0, by = 0
    for pt in [32.0, 30.0] {        // the picker draws most emoji at 32 points, some a little smaller
    guard let font = NSFont(name: "Apple Color Emoji", size: pt) else { return nil }
    let glyph = bitmap(box, box) { ctx in
      let line = CTLineCreateWithAttributedString(NSAttributedString(string: base, attributes: [.font: font]))
      let b = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
      ctx.textPosition = CGPoint(x: (CGFloat(box) - b.width) / 2 - b.minX, y: (CGFloat(box) - b.height) / 2 - b.minY)
      CTLineDraw(line, ctx)
    }
    var mask: [(Int, Int, Int, Int)] = []
    for y in 0..<box { for x in 0..<box { let i = (y * box + x) * 4; if glyph[i + 3] > 200 { mask.append(((y * W + x) * 4, Int(glyph[i]), Int(glyph[i + 1]), Int(glyph[i + 2]))) } } }
    guard mask.count >= 50 else { return nil }
    for oy in 0...(H - box) { for ox in 0...(W - box) {
      let o = (oy * W + ox) * 4; var sum = 0
      for (off, r, g, b) in mask { let j = o + off; sum += abs(Int(shot[j]) - r) + abs(Int(shot[j + 1]) - g) + abs(Int(shot[j + 2]) - b) }
      let sc = Double(sum) / Double(mask.count * 3)
      if sc < bestScore { bestScore = sc; bx = ox; by = oy }
    } }
    if bestScore < 12 { break }
    }
    // a true match scores around 10 (of 255); a different emoji scores 25 or more
    guard bestScore < 16 else { return nil }
    let col = (Double(bx) + 20 - 35.5) / 50, row = (Double(by) + 20 - 23.5) / 48        // the picker's grid: 6 columns, 50 by 48 points
    guard abs(col - col.rounded()) < 0.2, abs(row - row.rounded()) < 0.2, col > -0.5, col < 5.5, row > -0.5 else { return nil }
    return (Int(row.rounded()), Int(col.rounded()))
  }

  var cell: (Int, Int)?
  for term in terms.prefix(4) {
    AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, "" as CFString)
    AXUIElementSetAttributeValue(field, kAXFocusedAttribute as CFString, kCFBooleanTrue)
    usleep(200_000); typeText(term); usleep(1_100_000)
    guard s(field, kAXValueAttribute) == term else { closeOverlays(); die("couldn't type into the emoji picker") }
    if all(pop).contains(where: { s($0, kAXValueAttribute) == "No Results" }) { continue }
    cell = locate()
    if let c1 = cell { usleep(500_000); if let c2 = locate(), c2 == c1 {} else { usleep(700_000); cell = locate() } }   // wait for the results to settle
    if ProcessInfo.processInfo.environment["IMESSAGE_AX_DEBUG"] != nil { FileHandle.standardError.write("search \"\(term)\" -> \(String(describing: cell))\n".data(using: .utf8)!) }
    if cell != nil { break }
  }
  guard let cell else { closeOverlays(); die("couldn't find \(a[4]) in the emoji picker") }
  key(125); usleep(350_000)                                  // down: select the first result
  for _ in 0..<cell.0 { key(125); usleep(250_000) }
  for _ in 0..<cell.1 { key(124); usleep(250_000) }
  usleep(250_000); key(36)
  // the picker uses the skin tone saved in macos for an emoji. when none is saved
  // yet it opens a small chooser of buttons: take the plain one. one hand: the
  // plain emoji is the first button. two hands (handshake): the eleventh.
  for _ in 0..<12 {
    usleep(250_000)
    if lastEmojiTapback().0 > before { break }
    let tones = extraWindows().flatMap { all($0) }.filter { s($0, kAXRoleAttribute) == "AXButton" }
    if tones.isEmpty { continue }
    usleep(1_300_000)                 // the chooser ignores a press while it is still opening
    let fresh = extraWindows().flatMap { all($0) }.filter { s($0, kAXRoleAttribute) == "AXButton" }   // look again: the first ones go stale
    let same = fresh.filter { bare(attr($0, kAXDescriptionAttribute) as? String ?? "") == bare(base) }
    if ProcessInfo.processInfo.environment["IMESSAGE_AX_DEBUG"] != nil { FileHandle.standardError.write("tone chooser: \(tones.count) buttons, \(same.count) plain\n".data(using: .utf8)!) }
    if let pick = same.count >= 11 ? same[10] : same.first { AXUIElementPerformAction(pick, kAXPressAction as CFString) }
    // the press doesn't always take. escape in the chooser also settles on the default
    for _ in 0..<8 { usleep(250_000); if lastEmojiTapback().0 > before { break } }
    if lastEmojiTapback().0 <= before { closeOverlays() }
    break
  }
  // default tone (or on nothing); the database check below decides what happened
  if !extraWindows().isEmpty { closeOverlays() }
  //                                   // return: choose it
}
// check what actually landed
var landed = (0, "")
for _ in 0..<20 { usleep(250_000); landed = lastEmojiTapback(); if landed.0 > before { break } }
closeOverlays()
if landed.0 <= before { die("no tapback was sent") }
if plain(landed.1) == plain(a[4]) { print("ok"); exit(0) }
// the wrong emoji landed: take it off again
usleep(500_000)
var removed = false
let wrongRow = landed.0
if let b = currentBubble() {
  if let act = action(b, landed.1) { AXUIElementPerformAction(b, act as CFString) }
  else if let openPicker = action(b, "Tapback") {       // the tapback row shows the current emoji as a button: pressing it takes it off
    AXUIElementPerformAction(b, openPicker as CFString); usleep(1_200_000)
    if let btn = find({ s($0, kAXRoleAttribute) == "AXButton" && bare(s($0, kAXDescriptionAttribute)) == bare(landed.1) }) { AXUIElementPerformAction(btn, kAXPressAction as CFString) }
  }
  for _ in 0..<16 { usleep(250_000); if sql("select count(*) from message where ROWID = \(wrongRow)") == "0" || sql("select count(*) from message where is_from_me = 1 and associated_message_type = 3006 and ROWID > \(wrongRow)") != "0" { removed = true; break } }
}
closeOverlays()
die("the picker chose \(landed.1) instead of \(a[4])\(removed ? "; removed it again" : "; it could NOT be removed")", 4)
