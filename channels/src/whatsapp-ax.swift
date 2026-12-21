// whatsapp-ax: reads and presses controls in WhatsApp's main window through accessibility.
//   whatsapp-ax title                  name of the open chat ("" if none)
//   whatsapp-ax has <role> <label>     exit 0 if such a control exists
//   whatsapp-ax value <role> <label>   print its text value
//   whatsapp-ax press <role> <label>   press it
//   whatsapp-ax focus <role> <label>   give it keyboard focus
//   whatsapp-ax row <chat name>        press the chat list row with exactly that name
// exit 1 when the control isn't there. it has no way to type or send text.
import AppKit
import ApplicationServices

func clean(_ s: String) -> String {
  String(s.unicodeScalars.filter { !((0x200E...0x200F).contains($0.value) || (0x202A...0x202E).contains($0.value) || (0x2066...0x2069).contains($0.value)) })
}
func attr(_ e: AXUIElement, _ name: String) -> AnyObject? {
  var v: AnyObject?
  return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
}
func str(_ e: AXUIElement, _ name: String) -> String { clean((attr(e, name) as? String) ?? "") }

guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "net.whatsapp.WhatsApp").first else {
  FileHandle.standardError.write("whatsapp-ax: whatsapp isn't running\n".data(using: .utf8)!); exit(2)
}
let root = AXUIElementCreateApplication(app.processIdentifier)
guard let windows = attr(root, kAXWindowsAttribute) as? [AXUIElement], let window = windows.first else {
  FileHandle.standardError.write("whatsapp-ax: whatsapp has no window (or this terminal lacks accessibility access)\n".data(using: .utf8)!); exit(2)
}

// every element in the window, in reading order
var all: [AXUIElement] = []
func walk(_ e: AXUIElement, _ depth: Int) {
  all.append(e)
  guard depth < 60, let kids = attr(e, kAXChildrenAttribute) as? [AXUIElement] else { return }
  for k in kids { walk(k, depth + 1) }
}
walk(window, 0)

func find(_ role: String, _ label: String) -> AXUIElement? {
  all.first { str($0, kAXRoleAttribute) == role && str($0, kAXDescriptionAttribute) == label }
}

let a = CommandLine.arguments
switch a.count > 1 ? a[1] : "" {
case "title":
  let lead = "Messages in chat with "
  for e in all where str(e, kAXRoleAttribute) == "AXGroup" {
    let d = str(e, kAXDescriptionAttribute)
    if d.hasPrefix(lead) { print(String(d.dropFirst(lead.count))); exit(0) }
  }
  print(""); exit(0)
case "has" where a.count == 4:
  exit(find(a[2], a[3]) == nil ? 1 : 0)
case "value" where a.count == 4:
  guard let e = find(a[2], a[3]) else { exit(1) }
  print(str(e, kAXValueAttribute)); exit(0)
case "press" where a.count == 4:
  guard let e = find(a[2], a[3]) else { exit(1) }
  exit(AXUIElementPerformAction(e, kAXPressAction as CFString) == .success ? 0 : 3)
case "focus" where a.count == 4:
  guard let e = find(a[2], a[3]) else { exit(1) }
  exit(AXUIElementSetAttributeValue(e, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success ? 0 : 3)
case "row" where a.count == 3:
  // rows are the buttons between the "List of chats" group and the splitter
  var inList = false
  for e in all {
    let r = str(e, kAXRoleAttribute)
    if r == "AXSplitter" { break }
    if r == "AXGroup" && str(e, kAXDescriptionAttribute) == "List of chats" { inList = true }
    if inList && r == "AXButton" && str(e, kAXDescriptionAttribute) == a[2] {
      exit(AXUIElementPerformAction(e, kAXPressAction as CFString) == .success ? 0 : 3)
    }
  }
  exit(1)
default:
  FileHandle.standardError.write("usage: whatsapp-ax title | has|value|press|focus <role> <label> | row <chat name>\n".data(using: .utf8)!); exit(2)
}
