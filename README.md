# Rec

<p align="center">
  <a href="./shader-editor.png">
    <img src="./shader-editor.png" width="840" alt="Rec shader editor with a live desktop preview, GLSL code and saved shaders">
  </a>
</p>

**Rec** is a Windows x64 screen recorder built with Flutter and FFmpeg. Drag to select a region of
your desktop, then move the frame to follow the action as you record. You can pause and resume as
often as you like. Rec saves the recording as a single WebM file.

The built-in GLSL editor lets you write and save effects, compare them with the original desktop
feed, and preview the result beside the recording frame. Rec applies the shader at full resolution
when you save the video.

[Download the latest Windows x64 ZIP](https://github.com/cora32/Rec/releases/latest/download/Rec-windows-x64.zip) · [Build history](https://github.com/cora32/Rec/actions/workflows/windows.yml)

## Recording controls

On the primary display, drag with the left mouse button and release to start recording. Press
**Esc** during selection to exit.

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

Rec targets Windows 10 version 2004 or newer with Desktop Duplication and the x64 Visual C++ runtime. It assumes the primary monitor is DXGI output 0. Use the primary display and restart after changing display scaling or resolution. Selection is limited to the primary monitor.

The selector uses physical coordinates and rounds dimensions down to even numbers, with a 16 × 16 minimum. The toolbar stays above the frame when possible and clamps to the display edge otherwise. Windows capture exclusion keeps the toolbar out of the video on supported desktops. Protected content and secure desktops may be blank or interrupt capture.

## Shaders

Click **Shaders** beside the configuration gear. The selector hides while the editor is open. The left pane previews the primary display, with the editor excluded from capture. In the middle, edit the GLSL or load **Monochrome**, **Scanlines**, or **Original** from **Examples**. Rec recompiles after a short typing pause. Adjusting indentation, adding blank lines, or spacing out an expression keeps the live preview running. **Apply** preserves the formatting you typed. If compilation fails, the last working preview stays visible and the compiler message appears below the code.

Turn off **Enable preview** below the live feed to see the original desktop. Turn it on again to compare the effect. This switch starts on each time you open the editor and only affects the editor preview. Compilation and **Apply** still work in either mode.

In the code field, **Tab** inserts four spaces at the caret or indents each selected line by four spaces. **Shift+Tab** removes one indentation level. **Enter** carries the current line’s indentation to the next line, rounded to the nearest multiple of four. Five spaces become four, and six or seven become eight.

The **Saved shaders** list on the right stores named drafts in `%LOCALAPPDATA%\Rec\shaders.json`.
Click **Save new** to name a copy of the current code. Click any row, including the selected one,
to reload its saved code. Rec asks before discarding unsaved edits. **Cancel** keeps your current code.
Use **Ctrl+Z** to undo an edit and **Ctrl+Y** or **Ctrl+Shift+Z** to redo it. Loading a saved shader
starts a fresh undo history.
**Save** or **Ctrl+S** updates the selected row when you have unsaved changes. The pencil renames a
draft and the trash button removes it after confirmation. Drafts can include unfinished code.

When you close the editor, Rec remembers the selected row and the current code in
`%LOCALAPPDATA%\Rec\shader-session.json`. Your latest edits return the next time you open
**Shaders**, even if they were unfinished or you closed with **Esc** or **Cancel**. A dot marks
changes you can save to the selected row.

**Apply** sets the compiled effect for future recordings and returns to selection. **Cancel**, **Esc**, and closing the editor leave the active effect and saved drafts intact. To return to normal recording, reopen **Shaders** and click **Disable shader**. The **Original** example is a pass-through shader and still runs the export step.

During recording, the selection stays interactive. The processed preview follows the region on its right, then uses another free edge if necessary. It hides when there is no room and freezes while paused. Preview frames are limited to 640 × 360 at 15 fps. After **Stop**, the toolbar shows the amount of video rendered. The saved WebM uses the full selected resolution at 30 fps. Rendering adds a second VP8 encode, so saving takes longer and colors can differ slightly from the preview. If rendering fails, Rec keeps the original clips in the session folder.

### Writing an effect

Shaders require an OpenGL 3.3 driver. Write a single GLSL 330 fragment function in the Shadertoy style. Rec supplies the version directive, uniforms and entry point. For example, this swaps red and blue.

```glsl
void mainImage(out vec4 color, in vec2 pixel) {
    vec2 uv = pixel / iResolution.xy;
    color = texture(iChannel0, uv).bgra;
}
```

| Input | Meaning |
| --- | --- |
| `sampler2D iChannel0` | Current input image with the origin at the bottom left |
| `vec3 iResolution` | Width and height of the current render target, followed by 1 |
| `float iTime` | Elapsed video seconds, excluding pauses |
| `float iTimeDelta` | Duration of one output frame in seconds |
| `int iFrame` | Zero-based output frame index |

Use normalized coordinates to keep effects consistent across different preview and output sizes. Rec always writes opaque pixels. Additional channels, audio and multipass buffers are outside this shader interface.

## Configuration

Use the gear next to **Select region** to edit both folders. Type an absolute path or click the
folder icon inside each field. **Save** creates missing folders, checks write access, and stores
preferences in `%LOCALAPPDATA%\Rec\settings.json`. **Cancel** or **Esc** closes the panel without
applying changes.

**Video quality** ranges from 0 (lowest) to 63 (highest). The default of 31 keeps the original bitrate target. The slider adjusts both VP8 constrained quality and the bitrate budget for each segment and the shader export. The MB/s estimate uses that budget for the full display and includes audio when enabled. Drag a selection to see the estimate for your region. Actual sizes vary with motion and detail.

**Record audio** is off by default. Turn it on to include system sound from the default Windows playback device. This captures all apps playing through that device, including notifications. The microphone is never opened. Pause stops audio and video together. Resume checks the default device again. If the device is unavailable, select a working playback device or turn off audio before recording.

**Open folder after saving** is enabled by default. After **Stop**, Rec returns to selection and asks Windows to open the folder behind the overlay without taking keyboard focus. Press **Esc** to exit Rec and see the folder. **Save and exit** opens the folder normally. Cancellation never opens a folder.

## Media files

- Finished video defaults to `.\recs\rec-<timestamp>.webm` (VP8, target 30 fps, optional stereo Opus at 128 kb/s).
- Each session has its own folder under the temporary segments directory, which defaults to
  `.\recs\segments`. Single segments are renamed directly on the same drive. Cross-drive saves copy
  to a temporary file in the destination before publishing. Multiple segments are joined with FFmpeg
  stream copy before moving the result into place.
- The FFmpeg working directory and its TEMP, TMP, and TMPDIR variables point to the finished recordings folder. Rec never saves a full-monitor intermediate recording. OS caching and paging remain under Windows control.
- Keep enough free space for the parts and the final file during a join. Successful saves remove their own session folders. Failed sessions may leave playable parts for recovery. Preserve those parts until you have checked the recording.

## Architecture

`main.dart` registers the production dependencies with GetIt. The controller accepts dependencies through its constructor so tests can use fakes.

The recorder and shader editor share a `VideoCaptureSource`. It supplies a filter or one FFmpeg input device at the requested frame rate. When **Record audio** is enabled, the recorder opens an `AudioCaptureSource` for each segment and releases it when that segment ends. A direct audio input only needs FFmpeg arguments. A source that starts a helper also supplies cleanup and failure reporting.

The Windows implementations live in `lib/infrastructure/capture/windows`. GetIt wires `DdagrabVideoSource` and `WasapiAudioSource` into the shared pipeline. The integration check substitutes generated video and audio through the same interfaces, so it never needs access to a desktop or playback device.

- **domain** defines physical capture geometry, encoding configuration, and the recorder contract.
- **application** uses a Cubit to coordinate selection, startup, recording, pause, saving, and exit. The toolbar timer stops during pauses.
- **presentation** paints the translucent selection mask and renders the toolbar in the same Flutter window.
- **infrastructure** launches FFmpeg, drains progress and error streams, manages segments, and sends live crop coordinates via dartzmq. Two request sockets allow both axes to update concurrently. Requests use an ephemeral IPv4 loopback port per segment. FFmpeg's ZMQ filter accepts unauthenticated commands, so use on a trusted local machine.
- **native/shader** builds `rec_shader`, an isolated C++ OpenGL worker shared by the editor, recording preview and export. Each worker reads the shader source and RGBA frames from stdin and writes rendered frames to stdout. GLFW provides a hidden context. The renderer also builds for Linux with X11, while the capture and overlay integration currently target Windows.
- **rec_audio.exe** captures the default playback device through WASAPI loopback. It sends 48 kHz stereo PCM to FFmpeg over a local named pipe and fills idle periods with silence. Each WebM segment contains its own Opus track when enabled. Joining and shader export copy the compressed audio directly.
- **windows/runner** implements a small method channel for the cursor, window placement and shutdown. A Win32 window region cuts out the recording interior so applications under it continue to receive input.

On Windows, FFmpeg uses `ddagrab → hwdownload → BGRA → zmq → crop → YUV420P → libvpx`. Every frame crosses from the GPU to system memory before cropping. Large displays increase capture bandwidth even for small crops. Only the crop is encoded. Live moves keep the process running. FFmpeg receives `q` to finish a segment before pause or stop.

With a shader active, FFmpeg splits the video immediately after the movable crop. The original segment is encoded as usual. A second output feeds the preview, which skips frames when rendering falls behind. On save, FFmpeg decodes the segment manifest into the shader worker and a second FFmpeg process encodes the result. Full-resolution raw frames stay in pipes. The editor runs in a second instance of Rec with the `--shader-editor` flag.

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

CMake downloads GLFW 3.4 on the first build and checks its pinned SHA-256 digest. Keep `rec_audio.exe` and `rec_shader.exe` next to `rec.exe` when distributing the app.

The bootstrap script verifies the pinned archive hash and stages [Gyan's FFmpeg 9.1 essentials build](https://www.gyan.dev/ffmpeg/builds/) for CMake. The binary is GPLv3. Its license, configuration and source reference are included in `tools\ffmpeg`. Review the source distribution requirements before publishing binaries.

For the media integration check, run the following from the project root after building. It uses a generated test pattern and test tone, checks plain and shader exports with and without audio across crop changes and a pause, tests the editor examples and verifies recovery after a failed export. The test removes its temporary directory afterward.

```powershell
$env:Path = "$(Resolve-Path build\windows\x64\runner\Release);$env:Path"
dart run tool/check_recording.dart .\tools\ffmpeg\ffmpeg.exe .\build\windows\x64\runner\Release\rec_shader.exe
```
