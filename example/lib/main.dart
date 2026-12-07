import 'package:flutter/material.dart';
import 'package:lyrics_captions/lyrics_captions.dart';

void main() {
  runApp(const LyricsCaptionsExampleApp());
}

class LyricsCaptionsExampleApp extends StatelessWidget {
  const LyricsCaptionsExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'lyrics_captions example',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF4C8DFF)),
        useMaterial3: true,
      ),
      home: const _HomePage(),
    );
  }
}

class _HomePage extends StatelessWidget {
  const _HomePage();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('lyrics_captions')),
      body: Center(
        child: FilledButton.icon(
          icon: const Icon(Icons.lyrics_outlined),
          label: const Text('Open lyrics'),
          onPressed: () {
            LyricsCaptions.style = LyricsCaptionsStyle.light(
              typography: LyricsCaptionsTypography.fromFontFamily(
                Theme.of(context).textTheme.bodyMedium?.fontFamily,
              ),
            );
            LyricsCaptions.show(
              context,
              const LyricsCaptionsRequest(
                song: 'Imagine',
                artist: 'John Lennon',
                album: 'Imagine',
                durationSec: 183,
              ),
            );
          },
        ),
      ),
    );
  }
}
