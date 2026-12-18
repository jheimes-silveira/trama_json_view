import 'package:material_ui/material_ui.dart';
import 'package:trama_json_view/trama_json_view.dart';

void main() {
  runApp(const ExampleApp());
}

class ExampleApp extends StatefulWidget {
  const ExampleApp({super.key});

  @override
  State<ExampleApp> createState() => _ExampleAppState();
}

class _ExampleAppState extends State<ExampleApp> {
  ThemeMode _mode = ThemeMode.light;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'trama_json_view example',
      debugShowCheckedModeBanner: false,
      themeMode: _mode,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF6366F1)),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF818CF8),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: DemoPage(
        isDark: _mode == ThemeMode.dark,
        onToggleTheme: () => setState(() {
          _mode = _mode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
        }),
      ),
    );
  }
}

class DemoPage extends StatefulWidget {
  const DemoPage(
      {super.key, required this.isDark, required this.onToggleTheme});

  final bool isDark;
  final VoidCallback onToggleTheme;

  @override
  State<DemoPage> createState() => _DemoPageState();
}

class _DemoPageState extends State<DemoPage> {
  late final TrJsonViewController _controller = TrJsonViewController(
    json: const {
      'name': 'trama_json_view',
      'author': 'Jheime Silveira',
      'version': '0.1.0',
      'features': [
        'Tree view',
        'Text view',
        'Search',
        'Bracket diagnostics',
        'Format / Minify / Sort keys',
      ],
      'platforms': {
        'android': true,
        'ios': true,
        'web': true,
        'desktop': true,
      },
      'license': 'MIT',
    },
    initialExpandDepth: 2,
  );

  String _lastStatus = 'Ready';

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('trama_json_view'),
        actions: [
          IconButton(
            tooltip: widget.isDark ? 'Light mode' : 'Dark mode',
            onPressed: widget.onToggleTheme,
            icon: Icon(widget.isDark ? Icons.light_mode : Icons.dark_mode),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonal(
                  onPressed: _controller.format,
                  child: const Text('Format'),
                ),
                FilledButton.tonal(
                  onPressed: _controller.minify,
                  child: const Text('Minify'),
                ),
                FilledButton.tonal(
                  onPressed: _controller.sortKeys,
                  child: const Text('Sort keys'),
                ),
                FilledButton.tonal(
                  onPressed: () {
                    _controller.setText('{"broken": [1, 2}');
                  },
                  child: const Text('Broken sample'),
                ),
                FilledButton.tonal(
                  onPressed: () {
                    setState(() {
                      _lastStatus = _controller.isValid
                          ? 'Valid JSON (${trJsonCountNodes(_controller.value)} nodes)'
                          : 'Invalid JSON (${_controller.diagnostics.length} issues)';
                    });
                  },
                  child: const Text('Check status'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(_lastStatus, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 12),
            Expanded(
              child: TrJsonView(
                controller: _controller,
                onChanged: (value) =>
                    setState(() => _lastStatus = 'Changed (valid)'),
                onErrorsChanged: (errors) => setState(() {
                  _lastStatus = errors.isEmpty
                      ? 'Valid'
                      : 'Invalid: ${errors.first.message}';
                }),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
