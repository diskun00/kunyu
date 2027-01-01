// Pasting a dictation: put it on the clipboard, press ⌘V in the front app, then give the clipboard back.
// Timings and the list of remote-desktop apps come from Hex (github.com/anomalyco/hex, MIT).
import Cocoa

/// Off by default. `defaults write me.diskun.kunyu keepOnClipboard -bool true` leaves the dictation on the clipboard.
var keepOnClipboard: Bool { UserDefaults.standard.bool(forKey: "keepOnClipboard") }

enum Paste {
    /// How long the dictation stays on the clipboard before the earlier content comes back.
    static let restoreDelay = 0.5
    /// Apps read a paste asynchronously (Electron, browsers): nothing touches the clipboard this soon after ⌘V.
    static let settle = 0.1

    /// Remote desktop, screen sharing and VM windows track ⌘ from their own event stream: keys posted in one
    /// instant arrive as a bare "v". They get a longer gap between the key events.
    static let remoteApps = ["com.microsoft.rdc.macos", "com.microsoft.windowsapp", "com.apple.ScreenSharing",
                             "com.philandro.anydesk", "com.amazon.workspaces"]
    static let remoteFamilies = ["com.vmware.", "com.omnissa.", "com.parallels.", "com.utmapp.", "org.virtualbox.",
                                 "com.citrix.", "com.p5sys.jump.", "com.edovia.screens", "com.realvnc.",
                                 "com.teamviewer.", "tv.parsec.", "com.lemonmojo.royaltsx", "com.devolutions.",
                                 "com.splashtop.", "com.moonlight-stream."]
    /// Horizon copies the clipboard to the remote session in the background: it needs time before ⌘V and after.
    static let syncingFamilies = ["com.omnissa.horizon", "com.vmware.horizon"]

    static func isRemote(_ id: String?) -> Bool {
        guard let id = id?.lowercased() else { return true }  // unknown app: the safe pace
        return remoteApps.contains { $0.lowercased() == id } || remoteFamilies.contains { id.hasPrefix($0) }
    }

    static func syncsClipboard(_ id: String?) -> Bool {
        guard let id = id?.lowercased() else { return false }
        return syncingFamilies.contains { id.hasPrefix($0) }
    }

    /// A restore not done yet: what to put back, and the clipboard's changeCount that allows it.
    private static var pending: (items: [NSPasteboardItem], mark: Int, work: DispatchWorkItem)?
    private static var lastKeyAt = Date.distantPast

    /// Main thread. `placed` gets the clipboard's changeCount once the dictation is on it.
    static func paste(_ text: String, placed: @escaping (Int) -> Void) {
        let wait = settle - Date().timeIntervalSince(lastKeyAt)
        if wait > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) { paste(text, placed: placed) }
            return
        }
        let pb = NSPasteboard.general
        let app = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        // Back-to-back dictations: the clipboard still holds the last one, so keep the user's earlier content.
        var saved: [NSPasteboardItem]?
        if !keepOnClipboard {
            if let p = pending, pb.changeCount == p.mark { saved = p.items } else { saved = snapshot(pb) }
        }
        pending?.work.cancel()
        pending = nil
        pb.clearContents()
        pb.setString(text, forType: .string)
        let mark = pb.changeCount
        placed(mark)
        let syncs = syncsClipboard(app)
        // 50 ms so the just-released Option key can't leak into the paste.
        DispatchQueue.main.asyncAfter(deadline: .now() + (syncs ? 0.4 : 0.05)) {
            pressCommandV(gap: isRemote(app) ? 0.015 : 0.003)
            lastKeyAt = Date()
            guard let saved else { return }
            let work = DispatchWorkItem {
                pending = nil
                // Only if the clipboard still holds our dictation: never overwrite something copied since.
                if NSPasteboard.general.changeCount == mark { restore(saved) }
            }
            pending = (saved, mark, work)
            DispatchQueue.main.asyncAfter(deadline: .now() + (syncs ? 3 : restoreDelay), execute: work)
        }
    }

    /// Puts the earlier clipboard back right away (when quitting).
    static func flush() {
        guard let p = pending else { return }
        p.work.cancel()
        pending = nil
        if NSPasteboard.general.changeCount == p.mark { restore(p.items) }
    }

    /// A copy of every item and type on the clipboard (text, images, files, rich text).
    static func snapshot(_ pb: NSPasteboard) -> [NSPasteboardItem] {
        (pb.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for type in item.types {
                if let data = item.data(forType: type) { copy.setData(data, forType: type) }
            }
            return copy
        }
    }

    static func restore(_ items: [NSPasteboardItem]) {
        let pb = NSPasteboard.general
        pb.clearContents()
        if !items.isEmpty { pb.writeObjects(items) }
    }

    /// ⌘V as a real keyboard sends it: ⌘ down (a flags change), V down, V up, ⌘ up, `gap` seconds apart.
    static func pressCommandV(gap: TimeInterval) {
        let src = CGEventSource(stateID: .combinedSessionState)
        let command: CGKeyCode = 55, v: CGKeyCode = 9
        let steps: [(CGKeyCode, Bool, CGEventFlags)] = [(command, true, .maskCommand), (v, true, .maskCommand),
                                                         (v, false, .maskCommand), (command, false, [])]
        for (i, (key, down, flags)) in steps.enumerated() {
            if i > 0 { usleep(useconds_t(gap * 1_000_000)) }
            guard let e = CGEvent(keyboardEventSource: src, virtualKey: key, keyDown: down) else { continue }
            if key == command { e.type = .flagsChanged }
            e.flags = flags
            e.post(tap: .cghidEventTap)
        }
    }
}
