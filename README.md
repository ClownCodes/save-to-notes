# Save to Notes

Save to Notes is a local, native macOS toolbar for capturing tutoring content directly into categorized notes. It uses Apple's ScreenCaptureKit for independent screen capture and PDFKit for local PDF generation. It has no network features, third-party dependencies, terminal requirement, or separately installed runtime.

## Requirements

- macOS 14 Sonoma or later
- No permanent Screen Recording permission is required; Apple’s secure content-sharing picker authorizes the selected source for the current app session
- An Intel Mac for the included prebuilt 1.3.7 package

The source can be built for Apple Silicon or as a universal binary with a matching current Xcode/Command Line Tools installation.

## Install and first run

1. Unzip `Save-to-Notes-1.3.7-macOS-x86_64.zip` if you received the archive.
2. Drag **Save to Notes.app** into Applications, then double-click it.
3. In the setup window, click **Choose Tutoring View…** and select either the tutoring window or an entire display in Apple’s system picker.
4. This explicit system selection authorizes only that content for the current app session; no Privacy & Security toggle or app restart is needed.
5. Choose a local output folder and save settings.

Because this local build is ad-hoc signed rather than Apple-notarized, Gatekeeper may require the first launch via Control-click → **Open**. The app does not need a terminal at runtime.

## Use

Click **✓ Key concept**, **! Common mistake**, or **▣ Example**, then drag over the desired content. Release to save the full-quality PNG immediately. A click without a drag captures the entire configured tutoring view. Press Escape to cancel.

When the session ends, click **Finish session**. If there are no screenshots, the session finishes immediately without creating a PDF. Otherwise, the review window groups every screenshot under **Key concepts**, **Common mistakes**, and **Examples** and provides an optional notes/comments field beside each image. Comments are limited to 750 characters and save locally as they are entered. **Continue capturing** returns to the toolbar without losing the comments. **Finish & Create PDF** creates the single final categorized `notes.pdf`; empty comment fields add no unused comment area to their pages.

Click **⚑ Report behavior** to record an inappropriate-behavior or safety concern. The short questionnaire collects one or more behavior types, urgency, an optional local identifier, a required factual description, and optional action already taken. Saving creates both a readable text report and structured JSON locally; nothing is transmitted automatically. If saving fails, the completed form remains open for another attempt.

Use **⚑ Report behavior** after the tutoring session if an incident needs to be documented. Reporting remains optional and separate from screenshot review.

The floating toolbar and selection overlay are excluded from display captures. On the first save, the app creates a folder named for the local date and time when you selected the tutoring view for that session. The session folder can contain:

The toolbar automatically appears centered at the top of the active screen and recenters when the display layout or resolution changes. It remains movable if the tutor wants to reposition it temporarily.

The three capture-category buttons stay grouped on the left side of the toolbar; **Report behavior** and **Finish session** are separated on the right.

The toolbar's close and minimize controls are enabled. Closing hides the toolbar without discarding the session; clicking the application icon restores it. Reopening also restores and recenters a minimized toolbar.

- `images/0001-key-concept.png`, etc., in capture order
- `notes.pdf`, created only when the review is finished and grouped into **Key concepts**, **Common mistakes**, and **Examples** sections; optional comments appear directly below their screenshot with no extra divider or comment page
- `reports/0001-behavior-report.txt` and `.json` for locally recorded behavior concerns
- `session.json`, an ordered manifest containing timestamps, SHA-256 hashes, and optional screenshot comments

Identical PNG captures are skipped. Final PDF generation writes to a temporary file and atomically replaces `notes.pdf`, so a failed finalization does not overwrite an existing PDF. Global capture order remains recorded in the PNG filenames and `session.json`. If PDF generation fails, every full-quality PNG and saved comment remains in the session folder. Status is always shown in the active window.

Settings are available from the **Save to Notes** app menu (Command-comma). **Show Current Session in Finder** opens the active session.

The output folder is remembered. After finishing a session, click any capture category to start the next one. The macOS picker asks you to choose the tutoring view for that session. Capture errors appear in a separate dialog.

Clicking the application icon again restores whichever app window is active: setup, the behavior-report form, or the capture toolbar.

## Build from source

With a matching Xcode or Apple Command Line Tools installation:

```sh
./Scripts/make-icon.sh
./Scripts/run-tests.sh
./Scripts/build-app.sh
```

`make-icon.sh` uses Apple's `iconutil`; on systems where `iconutil` rejects an otherwise valid iconset, it falls back to the free Pillow package. The already-generated `AppIcon.icns` is committed, so rebuilding the icon is optional.

The application is written in Swift/AppKit and uses only free system frameworks: AppKit, ScreenCaptureKit, PDFKit, CoreGraphics, Foundation, and CryptoKit.

## Test coverage

The dependency-free test executable covers:

- lower-left overlay to top-left bitmap crop conversion
- empty selection returning the complete image
- ordered filenames, delayed PDF finalization, and combined categorized PDF creation
- optional per-screenshot comment persistence in `session.json`
- SHA-256 duplicate suppression across categories
- invalid-image rejection without advancing capture order
- local behavior-report validation, ordering, readable text output, and JSON round-trip

The Apple content picker and capture itself require an interactive macOS user session and are therefore verified manually rather than in the headless core test executable.

## Packaging notes

The included app is an ad-hoc-signed Intel (`x86_64`) build for macOS 14+. It is not notarized because no Apple Developer signing identity is available in this environment. A notarized universal installer requires an Apple Developer ID certificate, an Apple Silicon-capable toolchain/runner, and notarization credentials. The source and packaging script are included for that release step.
