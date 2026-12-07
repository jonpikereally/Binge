//
//  FolderAccess.swift
//  Binge
//
//  iPad only. iPadOS lets an app into a folder only after you pick it in the
//  Files picker, and only until the app quits. To keep that permission, Binge
//  saves a bookmark for every library folder you add and opens it again at
//  each launch.
//
//  A bookmark can come back pointing at a different path, for example a NAS
//  share that Files mounted under a new name. Library moves the folder and
//  its episodes to the new path (Library.relocateFolder), so nothing is lost.
//  A bookmark that can't be opened at all means the folder has to be added
//  again (BG-206).
//

#if os(iOS)
import Foundation

enum FolderAccess {
    /// UserDefaults key: library folder path → bookmark data.
    static let bookmarksKey = "library.folderBookmarks"

    /// What reopening the saved folders found.
    struct Restored: Sendable {
        /// Folders whose bookmark now points somewhere else: (stored path, new path).
        var moved: [(from: String, to: String)] = []
        /// Folders Binge can't get into any more.
        var lost: [String] = []
    }

    /// Starts reading a folder you just picked and remembers it for later
    /// launches. Returns the URL to add to the library.
    static func remember(_ url: URL) -> URL {
        _ = url.startAccessingSecurityScopedResource()
        if let data = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
            var all = saved()
            all[LibraryPath.normalized(url)] = data
            UserDefaults.standard.set(all, forKey: bookmarksKey)
        }
        return url
    }

    /// Forgets a folder removed from the library.
    static func forget(_ path: String) {
        var all = saved()
        guard all.removeValue(forKey: path) != nil else { return }
        UserDefaults.standard.set(all, forKey: bookmarksKey)
    }

    /// Reopens every saved folder for this run of Binge. `libraryPaths` are the
    /// library's folders; one with no bookmark at all counts as lost. Can be
    /// slow when a NAS doesn't answer, so call it off the main thread.
    static func restoreAll(libraryPaths: [String]) -> Restored {
        var all = saved()
        var restored = Restored()
        var changed = false
        for path in libraryPaths {
            guard let data = all[path] else {
                restored.lost.append(path)
                continue
            }
            var isStale = false
            guard let url = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil,
                                     bookmarkDataIsStale: &isStale),
                  url.startAccessingSecurityScopedResource() else {
                restored.lost.append(path)
                continue
            }
            let newPath = LibraryPath.normalized(url)
            if isStale || newPath != path,
               let fresh = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
                all[path] = nil
                all[newPath] = fresh
                changed = true
            }
            if newPath != path { restored.moved.append((from: path, to: newPath)) }
        }
        if changed { UserDefaults.standard.set(all, forKey: bookmarksKey) }
        return restored
    }

    private static func saved() -> [String: Data] {
        UserDefaults.standard.dictionary(forKey: bookmarksKey) as? [String: Data] ?? [:]
    }
}
#endif
