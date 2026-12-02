import 'dart:async';

import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

import '../study/quran_page.dart';
import 'tahfidz_models.dart';

class TahfidzRecitation extends StatefulWidget {
  const TahfidzRecitation({required this.verse, super.key, this.content});
  final TahfidzVerse verse;
  final QuranContent? content;

  @override
  State<TahfidzRecitation> createState() => _TahfidzRecitationState();
}

class _TahfidzRecitationState extends State<TahfidzRecitation> {
  late final _content = widget.content ?? QuranContent();
  late var _surah = _content.load(number: widget.verse.surah);
  late final AppLifecycleListener _lifecycle;
  AudioPlayer? _player;
  StreamSubscription<PlayerException>? _errors;
  bool _hidden = false, _repeat = false, _loading = false;
  String? _error;
  int _playGeneration = 0;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onPause: _stop);
  }

  @override
  void didUpdateWidget(covariant TahfidzRecitation oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.verse.surah != widget.verse.surah) {
      _surah = _content.load(number: widget.verse.surah);
    }
    if (oldWidget.verse.label != widget.verse.label) _stop();
  }

  void _stop() {
    _playGeneration++;
    unawaited(_player?.stop().catchError((Object _) {}));
  }

  Future<void> _play(Uri source) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final player = _player ??= AudioPlayer();
    _errors ??= player.errorStream.listen((_) {
      if (mounted) setState(() => _error = 'Audio ayat terputus.');
    });
    final generation = ++_playGeneration;
    try {
      await player.setUrl(source.toString());
      if (!mounted || generation != _playGeneration) return;
      await player.setLoopMode(_repeat ? LoopMode.one : LoopMode.off);
      if (mounted && generation == _playGeneration) {
        unawaited(player.play().catchError((Object _) {}));
      }
    } on Object {
      if (mounted && generation == _playGeneration) {
        setState(() => _error = 'Audio tidak dapat diputar.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: FutureBuilder<Object>(
        future: _surah,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const LinearProgressIndicator(
              semanticsLabel: 'Memuat teks ayat',
            );
          }
          if (snapshot.hasError) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Teks dan audio belum tersedia. Status latihan tetap dapat dibuka.',
                ),
                TextButton(
                  onPressed: () => setState(
                    () => _surah = _content.load(number: widget.verse.surah),
                  ),
                  child: const Text('Muat ulang teks'),
                ),
              ],
            );
          }
          final data = snapshot.data;
          final rows = data is Map ? data['ayat'] : null;
          final ayah = rows is List
              ? rows
                    .whereType<Map>()
                    .where((row) => row['nomorAyat'] == widget.verse.ayah)
                    .firstOrNull
              : null;
          final text = ayah?['teksArab'];
          final audio = ayah?['audio'];
          final source = audio is Map
              ? audio.values
                    .whereType<String>()
                    .map(Uri.tryParse)
                    .whereType<Uri>()
                    .where(
                      (uri) => uri.scheme == 'https' && uri.host.isNotEmpty,
                    )
                    .firstOrNull
              : null;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.verse.label,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (!_hidden && text is String)
                Text(
                  text,
                  textDirection: TextDirection.rtl,
                  textAlign: TextAlign.right,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
              if (text is! String) const Text('Teks ayat tidak tersedia.'),
              Wrap(
                spacing: 8,
                children: [
                  if (text is String)
                    TextButton(
                      onPressed: () => setState(() => _hidden = !_hidden),
                      child: Text(
                        _hidden ? 'Tampilkan teks' : 'Sembunyikan teks',
                      ),
                    ),
                  if (source != null) ...[
                    TextButton(
                      onPressed: _loading ? null : () => _play(source),
                      child: const Text('Putar ayat'),
                    ),
                    TextButton(
                      onPressed: _player == null || _loading ? null : _stop,
                      child: const Text('Hentikan audio'),
                    ),
                    FilterChip(
                      label: const Text('Ulangi audio'),
                      selected: _repeat,
                      onSelected: (value) {
                        setState(() => _repeat = value);
                        unawaited(
                          _player?.setLoopMode(
                            value ? LoopMode.one : LoopMode.off,
                          ),
                        );
                      },
                    ),
                  ],
                ],
              ),
              if (_error case final error?) Text(error),
            ],
          );
        },
      ),
    ),
  );

  @override
  void dispose() {
    _lifecycle.dispose();
    unawaited(_errors?.cancel());
    unawaited(_player?.dispose());
    if (widget.content == null) _content.close();
    super.dispose();
  }
}
