# Meshembly

Meshembly is a 3D character model viewer built with Godot 4.7.2. Inspect a rig in motion, compare the same pose across six original characters, or import a model of your own. Character generation is planned for a future release.

![Tempo in the model library with the On comms pose selected](docs/screenshots/viewer.webp)

## Explore the viewer

Choose **Open viewer** or press Enter. Select a portrait or use the left and right arrow keys to change characters. Drag horizontally to rotate, scroll or pinch to zoom, and drag vertically while zoomed to pan. Double-click, double-tap or choose **Reset** to restore the camera.

![Vesper, Selene, Tempo, Aster, Delta and Gale in six different poses](docs/screenshots/lineup.webp)

The four tools below the character name control the preview.

| Tool | What you can do |
| --- | --- |
| Rename | Give a character a display name. Enter the original name to restore it. |
| Animations | Choose from six poses and six movement loops. Pause playback or cycle through 1×, 0.5× and 1.5× speed. |
| Physics | Tune hair and cloth motion. Select individual bones to adjust motion, visibility or rigid attachments. |
| Lighting | Adjust exposure, shadow depth, rim light and contact shadows. Recognized faces have additional shading controls. |

![Selene up close with the model lighting controls open](docs/screenshots/lighting.webp)

![Meshembly opening portrait with Vesper at ease](docs/screenshots/portrait.webp)

## Import MMD models

Choose **Import MMD** and select a PMX, PMD, ZIP or supported RAR file. If an archive contains several models, choose one variant. On desktop you can also drop a file into the window. On the Web, use a ZIP with the texture folders intact so the viewer can read them alongside the model.

## Build and run

Open [project.godot](project.godot) in the standard Godot 4.7.2 editor and press **F5**. Install matching export templates for release builds. The commands below run from the directory containing `project.godot` and assume the editor executable is named `godot` on your PATH. The three presets are also available under **Project → Export**.

### Linux x86-64

```sh
mkdir -p build/linux
touch build/.gdignore
godot --headless --import
godot --headless --export-release "Linux" build/linux/Meshembly.x86_64
cp art/RAR-NOTICE.md build/linux/
chmod +x build/linux/Meshembly.x86_64
./build/linux/Meshembly.x86_64
```

Distribute the executable, `Meshembly.pck` and the notice together. Restore the executable bit with `chmod +x` if you unpack a build made on Windows.

### Web

```sh
mkdir -p build/web
touch build/.gdignore
godot --headless --import
godot --headless --export-release "Web" build/web/index.html
cp art/RAR-NOTICE.md build/web/
python3 -m http.server 8000 --bind 127.0.0.1 --directory build/web
```

Open [the local viewer](http://127.0.0.1:8000/) in a WebGL 2 browser. For hosting, serve the entire `build/web/` directory over HTTP or HTTPS with the `.wasm` MIME type set to `application/wasm`. The Web preset uses the Compatibility renderer and a single thread.

### Windows x86-64

In PowerShell, run the following commands with the standard editor on your PATH.

```powershell
godot --headless --import
.\build.ps1 -Target 'Windows Desktop'
```

Launch `build\Meshembly.exe`. Keep `Meshembly.pck` and `RAR-NOTICE.md` beside it. **F11** toggles fullscreen and **Esc** opens the exit dialog.

[build-windows.ps1](build-windows.ps1) is a shortcut for the Windows target. The [PowerShell helper](build.ps1) also accepts `-Target Web` or `-Target Linux`. Both scripts use the same settings.

| Setting | Default | Override |
| --- | --- | --- |
| Editor | `godot` or `godot4` on PATH | `-Godot` or `$env:GODOT` |
| Templates | Godot’s installed templates | `-Templates` or `$env:GODOT_TEMPLATES` |
| Output | `build/` beside the project file | `-OutputDir` |

Command-line arguments take precedence over environment variables. If you supply a template directory, point it at the folder containing the release template files.

## Credits

Meshembly includes six original rigged characters, their texture atlases, procedural animation previews and cel shaders. The GDScript RAR reader draws on [RARLAB's format notes](https://www.rarlab.com/technote.htm) and [rardecode by Nicholas Waples](https://github.com/nwaples/rardecode). All three presets include the [BSD notice](art/RAR-NOTICE.md).
