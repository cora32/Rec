# Rec

[Download the latest Windows x64 ZIP](https://github.com/cora32/Rec/releases/latest/download/Rec-windows-x64.zip) · [Build history](https://github.com/cora32/Rec/actions/workflows/windows.yml)

A Windows x64 desktop recorder built with Flutter. Drag with the left mouse button on the primary display and release to start recording. Press **Esc** during selection to exit.

| Control | Behavior |
| --- | --- |
| Grip or timer | Move the fixed-size crop while recording or paused |
| Esc while recording or paused | Discard this recording and its segments, then return to selection |
| Pause / Resume or Space | Finish the current WebM segment or start the next one |
| Stop | Save one WebM and open the destination folder when enabled |
| Close / Alt+F4 | Save an active or paused recording before exiting |

Keyboard shortcuts apply while Rec has focus. This keeps typing in the recorded application from pausing or discarding the video.

## Run

Extract the entire ZIP and launch `rec.exe`. Keep the DLLs and the `data` and `tools` folders alongside it. The app uses the bundled FFmpeg executable and dartzmq native library. No global FFmpeg install, PATH change, or elevation is needed. The Windows account must be able to write to the selected folders.

Rec targets Windows 10 version 2004 or newer with Desktop Duplication and the x64 Visual C++ runtime. It assumes the primary monitor is DXGI output 0. Use the primary display and restart after changing display scaling or resolution. Mixed-monitor selection and audio are outside this version.

The selector uses physical coordinates and rounds dimensions down to even numbers, with a 16 × 16 minimum. The toolbar stays above the frame when possible and clamps to the display edge otherwise. Windows capture exclusion keeps the toolbar out of the video on supported desktops. Protected content and secure desktops may be blank or interrupt capture.

## Configuration

Use the gear next to **Select region** to edit both folders. Type absolute paths or use **Browse**. **Save** creates missing folders, checks write access, and stores preferences in `%LOCALAPPDATA%\Rec\settings.json`. **Cancel** or **Esc** closes the panel without applying changes.

**Open folder after saving** is enabled by default. After a successful save, Windows opens the folder in the registered file manager. Rec minimizes so the folder is visible. Restore Rec from the taskbar to select another region, or disable this setting to return to selection immediately. Closing while recording also saves and opens the folder before Rec exits. Cancellation never opens a folder.

## Media files

- Finished video defaults to `D:\recs\rec-<timestamp>.webm` (VP8, target 30 fps, no audio).
- Each session has its own folder under the temporary segments directory, which defaults to `D:\recs\segments`. Single segments are renamed directly on the same drive. Cross-drive saves copy to a temporary file in the destination before publishing. Multiple segments are joined with FFmpeg stream copy before moving the result into place.
- The FFmpeg working directory and its TEMP, TMP, and TMPDIR variables point to the finished recordings folder. Rec never saves a full-monitor intermediate recording. OS caching and paging remain under Windows control.
- Keep enough free space for the parts and the final file during a join. Successful saves remove their own session folders. Failed sessions may leave playable parts for recovery. Preserve those parts until you have checked the recording.

## Architecture

`main.dart` registers the production dependencies with GetIt. The controller accepts dependencies through its constructor so tests can use fakes.

- **domain** defines physical capture geometry, encoding configuration, and the recorder contract.
- **application** uses a Cubit to coordinate selection, startup, recording, pause, saving, and exit. The toolbar timer stops during pauses.
- **presentation** paints the translucent selection mask and renders the toolbar in the same Flutter window.
- **infrastructure** launches FFmpeg, drains progress and error streams, manages segments, and sends live crop coordinates via dartzmq. Two request sockets allow both axes to update concurrently. Requests use an ephemeral IPv4 loopback port per segment. FFmpeg's ZMQ filter accepts unauthenticated commands, so use on a trusted local machine.
- **windows/runner** implements a small method channel for the cursor, window placement and shutdown. A Win32 window region cuts out the recording interior so applications under it continue to receive input.

FFmpeg uses `ddagrab → hwdownload → BGRA → zmq → crop → YUV420P → libvpx`. Every frame crosses from the GPU to system memory before cropping. Large displays increase capture bandwidth even for small crops. Only the crop is encoded. Live moves keep the process running. FFmpeg receives `q` to finish a segment before pause or stop.

## Build and test

Every push builds and tests a Windows x64 ZIP in GitHub Actions. The latest successful build from the default branch is published to GitHub Releases. The bottom of Configuration shows the version from `pubspec.yaml` and the short Git commit used for the build. If you build from a source archive without Git metadata, the revision reads `unknown`.

Local release builds put the app in `build\windows\x64\runner\Release`.

Use Flutter with Dart 3.14.2 or newer in the 3.x series and Visual Studio with Desktop development with C++. From PowerShell in the project root run

```powershell
flutter pub get
.\tool\prepare_ffmpeg.ps1
flutter analyze
flutter test
flutter build windows --release
```

The bootstrap script verifies the pinned archive hash and stages [Gyan's FFmpeg 9.1 essentials build](https://www.gyan.dev/ffmpeg/builds/) for CMake. The binary is GPLv3. Its license, configuration and source reference are included in `tools\ffmpeg`. Review the source distribution requirements before publishing binaries.

For the media integration check, run the following from the project root after building. It uses a generated test pattern, verifies the decoded red / blue / red sequence across a crop change and a pause, and removes its own successful test video.

```powershell
$env:Path = "$(Resolve-Path build\windows\x64\runner\Release);$env:Path"
dart run tool/check_recording.dart .\tools\ffmpeg\ffmpeg.exe
```
