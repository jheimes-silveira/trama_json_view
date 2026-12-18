# trama_json_view

A modern, fast JSON editor for Flutter.
**Tree view** and **text view**, search, formatting, and precise bracket error marks.
Works on **Web**, Android, iOS, macOS, Windows, and Linux.

🇧🇷 [Leia em Português (Brasil)](README_pt_BR.md)

Built and maintained by **Jheime Silveira** as a complement to [`trama_ui`](https://pub.dev/packages/trama_ui).

## Features

- 🌲 **Tree view** - collapse/expand any block, edit keys and values inline, add / delete / duplicate / reorder nodes, change a node's type, copy its path or value. Virtualized for large documents.
- 📝 **Text view** - JSON text editor with line numbers and undo/redo. Invalid JSON never throws.
- 🔎 **Search in both views** - keys and values, next/previous match, match counter.
- ⚠️ **Precise error marks** - unclosed, unexpected, or mismatched brackets are reported with line/column and listed in the status bar. Click an error to jump to it.
- ✅ **Reliable on Web** - error positions come from the package's own parser (not `FormatException.offset`).
- 🎨 **Modern UI** - light and dark themes derived from your `ColorScheme` / `ThemeData`, fully customizable.
- 🌍 **Localizable** - all texts live in `TrJsonViewLabels` (pt-BR default, English preset included).
- 📦 **Minimal dependencies** - only [`material_ui`](https://pub.dev/packages/material_ui) on top of the Flutter SDK.

## Getting started

```yaml
dependencies:
  trama_json_view: ^0.1.1
```

```dart
import 'package:trama_json_view/trama_json_view.dart';
```

## Usage

### Basic

`TrJsonView` fills the space it is given, so put it in a `SizedBox`, `Expanded`, or a dialog with a bounded height.

```dart
SizedBox(
  height: 480,
  child: TrJsonView(
    json: '{"name": "Jheime", "tags": ["flutter", "dart"]}',
    onChanged: (value) => debugPrint('valid JSON: $value'),
  ),
)
```

`json` accepts either a JSON **text** (`String`) or an already decoded value (`Map`, `List`, ...). `onChanged` receives the decoded value and is only called when the document is **valid**.

### Using a controller

Create a `TrJsonViewController` when you want to drive the editor from outside:

```dart
class _MyState extends State<MyWidget> {
  late final controller = TrJsonViewController(json: initialJson);

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          children: [
            TextButton(onPressed: controller.format, child: const Text('Format')),
            TextButton(onPressed: controller.minify, child: const Text('Minify')),
            TextButton(
              onPressed: () => controller.setMode(TrJsonViewMode.text),
              child: const Text('Text'),
            ),
            TextButton(
              onPressed: controller.isValid ? () => save(controller.value) : null,
              child: const Text('Save'),
            ),
          ],
        ),
        Expanded(child: TrJsonView(controller: controller)),
      ],
    );
  }
}
```

| Member | Description |
| --- | --- |
| `value` | Last valid decoded value (`Map`, `List`, ...). |
| `text` | Current text exactly as typed. |
| `isValid` / `isEmpty` / `diagnostics` | Validity and the list of `TrJsonDiagnostic` (message, line, column). |
| `setText(String)` / `setJson(Object?)` | Replace the whole document, e.g. after loading from a server. |
| `format()` / `minify()` / `sortKeys()` | Transform a valid document. |
| `setMode(TrJsonViewMode)` / `toggleMode()` | Switch between tree and text. |
| `expandAll()` / `collapseAll()` | Expand/collapse the tree. |
| `openSearch()` / `setQuery(String)` / `nextMatch()` | Drive the search from code. |
| `undo()` / `redo()` | History. |
| `updateValue` / `renameKey` / `addChild` / `removeAt` / `duplicate` / `moveUp` / `moveDown` / `changeType` | Programmatic tree edits, addressed by `TrJsonPath`. |
| `goToDiagnostic(int)` | Jump to an error in the text view. |

### Callbacks

```dart
TrJsonView(
  json: text,
  onChanged: (value) {},         // valid documents only, decoded value
  onTextChanged: (text) {},      // every change, valid or not
  onErrorsChanged: (errors) {},  // empty list = valid
)
```

Invalid text never throws: `onChanged` is simply not called until the document is valid again, and `onErrorsChanged` tells you what is wrong.

### Options

```dart
TrJsonView(
  json: text,
  mode: TrJsonViewMode.tree,      // initial view
  readOnly: false,
  showToolbar: true,
  showStatusBar: true,
  showLineNumbers: true,
  indent: 2,
  initialExpandDepth: 1,
  theme: TrJsonViewTheme.light(), // or derive from your ColorScheme
  labels: const TrJsonViewLabels.ptBR(),
  toolbarActions: [IconButton(onPressed: save, icon: const Icon(Icons.check))],
)
```

## Theming

By default the editor follows `Theme.of(context)` (light or dark) and derives from `ColorScheme`. For full control:

```dart
TrJsonView(
  json: text,
  theme: TrJsonViewTheme.fromColorScheme(
    Theme.of(context).colorScheme,
  ).copyWith(
    style: TrJsonViewStyle.fromColorScheme(Theme.of(context).colorScheme).copyWith(
      radius: BorderRadius.circular(16),
      fontFamily: 'JetBrains Mono',
      keyColor: Colors.lightBlueAccent,
    ),
  ),
)
```

You can also register `TrJsonViewTheme` as a `ThemeExtension` in your app `ThemeData`.

## Localization

```dart
TrJsonView(labels: const TrJsonViewLabels.english())

// or override single strings
TrJsonView(labels: const TrJsonViewLabels.ptBR().copyWith(format: 'Formatar'))
```

## Limitations

- Besides **all** bracket problems, only the **first** syntax error is reported at a time (fix it and the next one appears).
- Editing in the tree re-formats the document with the configured `indent` (key order is preserved).
- While the text is invalid the tree keeps showing the last valid version, read-only, with a banner linking to the error.
- On Flutter Web, integers above 2^53 lose precision (a JavaScript limitation) when edited in the **tree**; the text view never rewrites your text.

## License

MIT - see [LICENSE](LICENSE).

## Author

**Jheime Silveira**
GitHub: [@jheimes-silveira](https://github.com/jheimes-silveira)

---

This package is a complement to [`trama_ui`](https://pub.dev/packages/trama_ui), a Flutter Design System library.
