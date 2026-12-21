// imessage-ax: adds a tapback to a message in Messages.app through accessibility.
//   imessage-ax react <conversation name> <message text> <reaction>
//   imessage-ax clear-draft
// <conversation name> is the name Messages shows for the chat (a group's name, or
// a person's name). <message text> is the start of the message to react to; the
// newest message from someone else that matches is used. <reaction> is one of:
// heart, thumbs-up, thumbs-down, haha, exclamation, question.
// it works with Messages in the background and never types. the only actions
// it will perform on a message are those six tapbacks.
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
  guard let w = (attr(root, kAXWindowsAttribute) as? [AXUIElement])?.first else { die("messages has no window (or this program lacks accessibility access)", 2) }
  return w
}
func all(_ from: AXUIElement) -> [AXUIElement] {
  var out: [AXUIElement] = []
  func walk(_ e: AXUIElement, _ d: Int) { out.append(e); if d < 40, let k = attr(e, kAXChildrenAttribute) as? [AXUIElement] { for c in k { walk(c, d + 1) } } }
  walk(from, 0); return out
}
func first(_ els: [AXUIElement], id: String) -> AXUIElement? { els.first { s($0, "AXIdentifier") == id } }

let a = CommandLine.arguments
if a.count == 2 && a[1] == "clear-draft" {
  guard let box = first(all(window()), id: "messageBodyField") else { die("no message box") }
  exit(AXUIElementSetAttributeValue(box, kAXValueAttribute as CFString, "" as CFString) == .success ? 0 : 3)
}
guard a.count == 5, a[1] == "react" else { die("usage: imessage-ax react <conversation name> <message text> <reaction>", 2) }
let conversation = clean(a[2]), wanted = clean(a[3])
guard let actionName = REACTIONS[a[4]] else { die("unknown reaction \(a[4]). one of: \(REACTIONS.keys.sorted().joined(separator: ", "))", 2) }
guard !wanted.isEmpty else { die("no message text given") }

// open the conversation if it isn't the one showing (a press, no keyboard focus needed)
if s(window(), kAXTitleAttribute) != conversation {
  guard let list = first(all(window()), id: "ConversationList") else { die("can't find the conversation list") }
  guard let row = all(list).first(where: { s($0, kAXDescriptionAttribute).hasPrefix(conversation + ", ") && actions($0).contains("AXPress") })
  else { die("no conversation named \"\(conversation)\" in the list") }
  AXUIElementPerformAction(row, kAXPressAction as CFString)
  var ok = false
  for _ in 0..<20 { usleep(250_000); if s(window(), kAXTitleAttribute) == conversation { ok = true; break } }
  guard ok else { die("couldn't open the conversation \"\(conversation)\"") }
  usleep(600_000)
}

// the newest bubble from someone else whose text starts with the wanted text
guard let transcript = first(all(window()), id: "TranscriptCollectionView") else { die("can't find the messages") }
let key = String(wanted.prefix(60))
let bubbles = all(transcript).filter { s($0, "AXIdentifier") == "Sticker" }
guard let bubble = bubbles.last(where: { let d = s($0, kAXDescriptionAttribute); return !d.hasPrefix("Your iMessage") && d.contains(", " + key) })
else { die("couldn't find that message on screen") }
guard let act = actions(bubble).first(where: { $0.hasPrefix("Name:\(actionName)\n") }) else { die("that message doesn't offer the \(a[4]) tapback") }
guard s(window(), kAXTitleAttribute) == conversation else { die("the conversation changed. nothing done.") }
let r = AXUIElementPerformAction(bubble, act as CFString)
if r != .success { die("the tapback action failed (\(r.rawValue))", 3) }
print("ok")
