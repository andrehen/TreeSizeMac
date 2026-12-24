<p align="center">
  <img src="TreeSizeMac/Assets.xcassets/AppIcon.appiconset/icon_128x128@2x.png" width="112" alt="TreeSizeMac icon">
</p>

# TreeSizeMac

**English (US)** · [Português (Brasil)](README.pt-BR.md)

Find out which folders take up the most space on your Mac and which contain the most files. TreeSizeMac scans a folder or drive and displays the results in an expandable tree, with the largest items first.

TreeSizeMac is built with Swift and SwiftUI. Scans run locally with read-only access. You can track progress and cancel a scan at any time.

<p align="center">
  <img src="docs/images/treesize-mac-analise-de-pasta.png" alt="TreeSizeMac showing disk usage and file counts for each item in the Pictures folder">
</p>

## How to use TreeSizeMac

Use the **Language** menu (**Idioma** in Portuguese) to switch between **English (US)** and **Português (Brasil)**.

1. Click **Choose Folder or Drive** or press **⌘O**.
2. Once the scan finishes, expand a folder to see how much space each item uses.
3. Click **Files** to find folders with many small files, such as `node_modules`. Click **Used** to sort by size again. Click the same column a second time to reverse the order.
4. Select one or more items and press **⌘O** to reveal them in Finder. You can also choose **Show in Finder** from the toolbar or context menu. While viewing results, press **⇧⌘O** to choose another folder or drive.

### Simulate deleting files and folders

Select an item or **⌘-click** to select multiple items. Right-click a selected item and choose **Mark as Deleted**. If some items are already marked, the action marks only the remaining items. Marked items have red icons and crossed-out names. The simulation bar shows the combined size of the marked items alongside the original scan total.

Marking a folder includes everything inside it. If you also mark an individual file inside that folder, its size counts only once. The file stays marked when you unmark the folder. Choose **Unmark as Deleted** from the item's context menu or **Clear Marks** to reset the simulation.

Marks last until the next scan. They leave files and exclusion rules unchanged. The estimate uses the sizes recorded during the scan. Actual space savings may vary, especially for files with multiple hard links.

### Exclusions and cancellation

Click **Exclusions…** in the toolbar. The default rule skips `Library/CloudStorage` on every volume and includes `Library/Mobile Documents`. Turn off the rule to include cloud providers such as Dropbox or to exclude just one provider by its full path.

Click **Add Folders…** to choose one or more folders. Use the minus button to remove an exclusion. TreeSizeMac saves your preferences on this Mac and applies them to future scans. Folders with the same name elsewhere remain included. You can still scan an excluded folder by selecting it directly. No files are deleted.

When a scan skips folders, the app displays **Partial Total**. Click **Skipped folders** to see their paths. File counts and sizes exclude those folders and everything inside them, including locally available files. The app lists exclusions separately from read errors.

After 10 seconds without an update, the app shows the **Last known folder**, the elapsed wait time, and, in Debug builds, the most recent operation. These details disappear when the scan resumes. The last known folder may simply be the last one that responded while the system waits for the next item. Open **Exclusions…** to add the suggested folder without navigating to it.

Click **Cancel** to request cancellation. If macOS is waiting for a synchronous read to finish, the task may remain active until the call returns. The warning stays visible while any tasks are pending, even during another scan. Press **⌘Q** to quit the app and end all tasks.

### Sample results

This example shows a 10 GB folder containing 30,121 files.

| Name | Files | Share of Total | Used ↓ |
| --- | ---: | ---: | ---: |
| ▾ Projects | 30,120 | 70% | 7 GB |
| ↳ node_modules | 30,000 | 50% | 5 GB |
| ↳ src | 120 | 20% | 2 GB |
| backup.zip | — | 30% | 3 GB |

**Files** includes files in the folder and all its subfolders. **Share of Total** uses the original selection as the denominator at every level. Here, the 7 GB used by `Projects` already includes the 5 GB used by `node_modules`.

### Keyboard shortcuts

| Shortcut | Action |
| --- | --- |
| ⌘O | Show selected items in Finder or choose a folder or drive from the start screen |
| ⇧⌘O | Choose another folder or drive while viewing results |
| ⌘R | Scan the selected path again |
| ↑ / ↓ | Select the previous or next item |
| → | Expand a folder or select its first child |
| ← | Collapse a folder or select its parent |
| Esc | Cancel the scan or close the read errors window |

## Understanding the results

- **Space Used** reflects the disk space macOS reports as allocated. Scans include hidden files and package contents. The scanner does not follow symbolic links.
- **Hard links** count as files at each path. When macOS provides a file identifier, the scanner counts the space only once. Other entries display **Counted**.
- **Estimated sizes** tracks cases where the scanner used the logical file size or could not verify whether a hard link had already been counted.
- **Read errors** mean the results may be incomplete. Click the count to see the affected paths and reasons. If a folder is inaccessible, the totals may omit all its files.

## Build and run

TreeSizeMac requires **macOS 26.2** or later. The build has been tested with **Xcode 26.3**. There are no external dependencies.

### From Terminal (Release)

Install the full version of Xcode and open it once to finish setup. In Terminal, go to the directory where you want to clone the project and run the following commands.

```sh
git clone https://github.com/andrehen/TreeSizeMac.git
cd TreeSizeMac
./build.sh
open build/Release/TreeSizeMac.app
```

The [build script](build.sh) uses the default `xcodebuild` output, builds in **Release** mode, and verifies the local code signature. The app is in **`build/Release/TreeSizeMac.app`**. To use it outside the repository, copy the `.app` bundle to **Applications** in Finder.

To rebuild, run `./build.sh` again from the repository root. If you copied the app to **Applications**, replace that copy with the new build. The `build/` directory also contains the build cache and is ignored by Git.

### From Xcode

1. Open `TreeSizeMac.xcodeproj` at the repository root.
2. Select the **TreeSizeMac** scheme and **My Mac** as the destination.
3. Press **⌘R** to build and run.

## Development

### How the scanner works

The [scanner](TreeSizeMac/DiskScanner.swift) uses **Swift and Foundation** to query file system metadata from macOS. It calculates totals in one pass through the directory tree without reading file contents. The scan relies entirely on native APIs.

#### Directory traversal

1. The scanner calls `startAccessingSecurityScopedResource()` for the selected folder. If access is granted, it releases that access when the function exits, including after an error or cancellation.
2. `FileManager` creates a directory enumerator that traverses the tree depth-first. The `includingPropertiesForKeys` parameter tells Foundation which metadata to prefetch in batches. The scan includes hidden items and the contents of packages such as photo libraries.
3. For each URL, the scanner calls `resourceValues(forKeys:)` to check the item type, available sizes, and hard link count. When it encounters an excluded folder, it calls `skipDescendants()` to skip the entire subtree.

#### Disk usage calculation

The scanner uses the first available value in the following order.

| Priority | `URLResourceValues` property | Value |
| --- | --- | --- |
| 1 | `totalFileAllocatedSize` | Total space allocated to the file, including associated metadata |
| 2 | `fileAllocatedSize` | Space allocated to the file's data |
| 3 | `fileSize` | Logical size in bytes, recorded as an estimate |

If none of these values is available, the scanner records a read error and omits the item from the totals.

When `linkCount` exceeds 1, the scanner requests the `fileResourceIdentifier` and stores identifiers in a `Set`. The first path encountered accounts for the file's size. Other paths with the same identifier add to the file count but contribute zero bytes. If the identifier is unavailable, the scanner includes the size and records an estimate.

#### Building the tree and reporting progress

A stack tracks open folders during traversal. When the scanner finishes a folder, it sorts the children by size in descending order, breaking ties by name. It then adds the folder's byte and file counts to its parent. The `DiskItem` tree stays in memory so the [navigation code](TreeSizeMac/ExplorerNavigation.swift) can expand folders and reorder results without scanning again.

The [SwiftUI interface](TreeSizeMac/ContentView.swift) starts the scan in a `Task.detached`. Each scan visits folders sequentially and sends progress updates to the `MainActor` at least 150 ms apart. An `OSAllocatedUnfairLock` from the `os` module protects the last known folder so the interface can query it even when the totals stop changing.

Cancellation is cooperative. The scanner checks for cancellation during enumeration and sorting. If a synchronous system call is in progress, the task must wait for it to return before exiting.

### Troubleshooting a stalled scan

Run the app from Xcode in **Debug** mode. The Release build produced by `build.sh` has diagnostics disabled. Each scan has a unique UUID. Every 5 seconds, the monitor logs its status to the `Scan` category in OSLog and to a local file. If Console hides private messages, check the file.

If the counters stop changing, wait 15 seconds, click **Cancel**, and leave the app open for another 15 seconds. In Finder, press **⇧⌘G** and paste the following path.

```text
~/Library/Containers/com.home.andrehen.TreeSizeMac/Data/Library/Logs/TreeSizeMac/
```

Open `scan.log`. When the file reaches about 2 MiB, it becomes `scan.previous.log`, replacing the previous copy. **The logs contain full paths in plain text.** Redact personal information before sharing them.

- `SKIPPED reason=cloudStorage` identifies the default rule. `SKIPPED reason=custom` identifies a path-based exclusion.
- `STALLED` means the same operation has been active for at least 10 seconds. During `nextObject`, `lastKnown` is the last item returned or the scan root. The next item is still unknown.
- `CANCEL_REQUESTED` marks the cancellation request. `cancelPending` shows how long the task has been waiting to exit since that request. Look for `WORKER_EXIT` with the same UUID to confirm the task has ended.
- `mainReplyAge` measures seconds since the main queue last responded. About 5 seconds is typical. `peakRSSMiB` is the process's peak resident memory usage since launch.
- If the scan remains stalled, pause execution in Xcode and run `thread backtrace all` in LLDB to identify the active call.

### Localization

To add a string, create a semantic key in [Localizable.xcstrings](TreeSizeMac/Localizable.xcstrings) and provide values for `pt-BR` and `en-US`. Name the key after its context and purpose, as in `scan.lastKnownFolder`. When changing only the wording, edit the values and keep the key.

Xcode generates `LocalizedStringResource` symbols at build time. Use `Text(.scanLastKnownFolder)` for a simple label and `Text(.summaryCounts(progress.folders, progress.files))` for the folder and file counts, in that order. In AppKit panels, use `locale.appString(.scanStart)` to respect the language selected in the app.

### Tests

With Xcode installed, run all three test programs from the repository root.

```sh
test_dir=$(mktemp -d)
swiftc -O TreeSizeMac/DiskScanner.swift TreeSizeMac/ScanDiagnostics.swift Tests/ScannerTests.swift \
  -o "$test_dir/scanner" && "$test_dir/scanner"
swiftc TreeSizeMac/DiskScanner.swift TreeSizeMac/ScanDiagnostics.swift TreeSizeMac/ExplorerNavigation.swift \
  Tests/ExplorerNavigationTests.swift -o "$test_dir/navigation" && "$test_dir/navigation"
swiftc -D DEBUG TreeSizeMac/DiskScanner.swift TreeSizeMac/ScanDiagnostics.swift Tests/DiagnosticsTests.swift \
  -o "$test_dir/diagnostics" && "$test_dir/diagnostics"
```

The tests cover recursive totals, links, read errors, cancellation, stall detection after cancellation, navigation, sorting, and path resolution for Finder.

## Future improvements

- **Bounded parallel scans** — Test scanning independent directories simultaneously with different concurrency limits.
- **Low-level macOS APIs** — Evaluate `getattrlistbulk` for batch metadata retrieval and compare its performance with the current approach.
- **Memory usage** — Measure and reduce the memory needed to represent trees with millions of files.
- **Built-in benchmark** — Display the average number of files processed per second alongside the total scan time.
