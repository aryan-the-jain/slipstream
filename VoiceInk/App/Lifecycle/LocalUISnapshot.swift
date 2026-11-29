#if LOCAL_BUILD
    import AppKit
    import SwiftUI

    /// Development aid for the local build: writes a picture of every main screen to a folder,
    /// without bringing the window to the front. Used to check a restyle by eye.
    ///
    ///     local/snapshot-ui.sh /some/folder
    ///
    /// It listens for a notification from this Mac only and makes no network calls.
    @MainActor
    enum LocalUISnapshot {
        static let notificationName = Notification.Name("com.prakashjoshipax.VoiceInk.local.snapshotUI")
        private static var observer: NSObjectProtocol?

        static func install() {
            guard observer == nil else { return }
            observer = DistributedNotificationCenter.default().addObserver(
                forName: notificationName, object: nil, queue: .main
            ) { notification in
                guard let folder = notification.object as? String else { return }
                Task { @MainActor in await run(folder: URL(fileURLWithPath: folder)) }
            }
        }

        private static func run(folder: URL) async {
            guard let window = WindowManager.shared.currentMainWindow(),
                  let view = window.contentView?.superview ?? window.contentView
            else {
                try? "no main window".write(to: folder.appendingPathComponent("error.txt"), atomically: true, encoding: .utf8)
                return
            }
            let navigation = MainWindowNavigation.shared
            let startView = navigation.selectedView
            let startAppearance = NSApp.appearance

            for (suffix, appearanceName) in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)] {
                NSApp.appearance = NSAppearance(named: appearanceName)
                try? await Task.sleep(nanoseconds: 400_000_000)
                for screen in ViewType.allCases {
                    navigation.selectedView = screen
                    try? await Task.sleep(nanoseconds: 700_000_000)
                    view.layoutSubtreeIfNeeded()
                    guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                    view.cacheDisplay(in: view.bounds, to: bitmap)
                    let name = screen.rawValue.lowercased().replacingOccurrences(of: " ", with: "-")
                    let file = folder.appendingPathComponent("\(name)-\(suffix).png")
                    try? bitmap.representation(using: .png, properties: [:])?.write(to: file)
                }
            }

            NSApp.appearance = startAppearance
            navigation.selectedView = startView
            try? "done".write(to: folder.appendingPathComponent("done.txt"), atomically: true, encoding: .utf8)
        }
    }
#endif
