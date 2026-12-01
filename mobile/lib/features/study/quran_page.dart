import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/auth/session.dart';
import 'study.dart';

bool validSurah(int number) => number >= 1 && number <= 114;

class QuranContent {
  QuranContent({
    http.Client? client,
    Future<Directory> Function()? cache,
    this.timeout = const Duration(seconds: 7),
  }) : _client = client ?? http.Client(),
       _cache = cache ?? getApplicationCacheDirectory;
  final http.Client _client;
  final Future<Directory> Function() _cache;
  final Duration timeout;
  static const _freshness = Duration(days: 1);

  void close() => _client.close();

  Future<Object> load({int? number, bool tafsir = false}) async {
    if ((number != null && !validSurah(number)) || (number == null && tafsir)) {
      throw const SessionIssue('Nomor surat di luar rentang.');
    }
    final resource = tafsir ? 'tafsir' : 'surat';
    final suffix = number == null ? '' : '/$number';
    File? file;
    try {
      final dir = await _cache();
      file = File('${dir.path}/equran-v2-$resource-${number ?? "index"}.json');
    } on Exception {
      // Online reading remains available without disk cache.
    }
    Object decode(String body) {
      final envelope = jsonDecode(body);
      final data = envelope is Map<String, dynamic> ? envelope['data'] : null;
      if (number == null && data is List && data.isNotEmpty) return data;
      if (number != null &&
          data is Map<String, dynamic> &&
          data[tafsir ? 'tafsir' : 'ayat'] is List &&
          data['nomor'] == number) {
        return data;
      }
      throw const FormatException('Konten Qur’an kosong.');
    }

    Future<Object?> readCache({required bool onlyFresh}) async {
      final cached = file;
      if (cached == null) return null;
      try {
        final stat = await cached.stat();
        if (stat.type != FileSystemEntityType.file) return null;
        final age = DateTime.now().difference(stat.modified);
        if (onlyFresh && (age.isNegative || age >= _freshness)) return null;
        return decode(await cached.readAsString());
      } on Exception {
        return null;
      }
    }

    final fresh = await readCache(onlyFresh: true);
    if (fresh != null) return fresh;
    try {
      final response = await _client
          .get(Uri.https('equran.id', '/api/v2/$resource$suffix'))
          .timeout(timeout);
      if (response.statusCode != 200) {
        throw const HttpException('Konten tidak tersedia');
      }
      final body = utf8.decode(response.bodyBytes);
      final data = decode(body);
      try {
        await file?.writeAsString(body);
      } on FileSystemException {
        /* Cache optional. */
      }
      return data;
    } on Exception {
      final fallback = await readCache(onlyFresh: false);
      if (fallback != null) return fallback;
      throw const SessionIssue(
        'Konten belum tersedia. Sambungkan internet dan coba lagi.',
      );
    }
  }
}

class QuranPage extends StatefulWidget {
  const QuranPage(this.backend, this.scope, {super.key, this.content});
  final StudyBackend backend;
  final Profile scope;

  /// Injectable reader so tests can serve fixtures without network access.
  final QuranContent? content;
  @override
  State<QuranPage> createState() => _QuranPageState();
}

class _QuranPageState extends State<QuranPage> {
  late final _content = widget.content ?? QuranContent();
  late Future<Object> _index = _content.load();
  String _term = '';
  @override
  void dispose() {
    _content.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: studyBack(context, widget.scope),
      title: const Text('Al-Qur’an'),
    ),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            decoration: const InputDecoration(
              labelText: 'Cari nama atau nomor surat',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (value) =>
                setState(() => _term = value.trim().toLowerCase()),
          ),
        ),
        Expanded(
          child: FutureBuilder(
            future: _index,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return Center(
                  child: TextButton(
                    onPressed: () => setState(() => _index = _content.load()),
                    child: Text(studyError(snapshot.error!)),
                  ),
                );
              }
              final rows = (snapshot.requireData as List)
                  .cast<Map<String, dynamic>>()
                  .where((row) {
                    final name =
                        '${row['namaLatin']} ${row['nama']} ${row['arti']}'
                            .toLowerCase();
                    return name.contains(_term) ||
                        row['nomor'].toString() == _term;
                  })
                  .toList();
              if (rows.isEmpty) {
                return const Center(child: Text('Surat tidak ditemukan.'));
              }
              return ListView.builder(
                itemCount: rows.length,
                itemBuilder: (context, index) {
                  final row = rows[index];
                  return ListTile(
                    leading: Text(row['nomor'].toString()),
                    title: Text(row['namaLatin'] as String),
                    subtitle: Text(row['arti'] as String),
                    trailing: Text(
                      row['nama'] as String,
                      textDirection: TextDirection.rtl,
                    ),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => _SurahPage(
                          widget.backend,
                          widget.scope,
                          _content,
                          row['nomor'] as int,
                          row['namaLatin'] as String,
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    ),
  );
}

class _SurahPage extends StatefulWidget {
  const _SurahPage(
    this.backend,
    this.scope,
    this.content,
    this.number,
    this.title,
  );
  final StudyBackend backend;
  final Profile scope;
  final QuranContent content;
  final int number;
  final String title;
  @override
  State<_SurahPage> createState() => _SurahPageState();
}

class _SurahPageState extends State<_SurahPage> {
  AudioPlayer? _player;
  StreamSubscription<PlayerException>? _audioErrors;
  late Future<Object> _surah = widget.content.load(number: widget.number);
  Future<Object>? _tafsir;
  bool _showTafsir = false;
  String _qari = '05';
  int? _bookmark;
  int? _playing;
  int? _jump;
  bool _audioLoading = false;
  bool _savingBookmark = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    unawaited(_readBookmark());
  }

  Future<void> _readBookmark() async {
    try {
      widget.backend.member(widget.scope);
      await widget.backend.check(widget.scope);
      final row = await widget.backend.client
          .from('quran_bookmarks')
          .select('ayat_nomor')
          .eq('user_id', widget.scope.id)
          .eq('surat_nomor', widget.number)
          .maybeSingle();
      if (mounted) setState(() => _bookmark = row?['ayat_nomor'] as int?);
    } catch (_) {
      if (mounted) {
        setState(
          () =>
              _message = 'Bookmark belum dapat dimuat. Bacaan tetap tersedia.',
        );
      }
    }
  }

  Future<void> _mark(int verse) async {
    if (_savingBookmark) return;
    setState(() => _savingBookmark = true);
    try {
      await widget.backend.check(widget.scope);
      await widget.backend.client
          .from('quran_bookmarks')
          .upsert({
            'user_id': widget.scope.id,
            'surat_nomor': widget.number,
            'ayat_nomor': verse,
          }, onConflict: 'user_id,surat_nomor')
          .select('ayat_nomor')
          .single();
      if (mounted) {
        setState(() {
          _bookmark = verse;
          _message = 'Bookmark ayat $verse tersimpan.';
        });
      }
    } catch (error) {
      if (mounted) setState(() => _message = studyError(error));
    } finally {
      if (mounted) setState(() => _savingBookmark = false);
    }
  }

  Future<void> _play(Map? sources, int verse) async {
    final link = sources?[_qari];
    final uri = link is String ? Uri.tryParse(link) : null;
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      setState(() => _message = 'Audio qari ini belum tersedia.');
      return;
    }
    setState(() {
      _audioLoading = true;
      _message = null;
    });
    try {
      final player = _player ??= AudioPlayer();
      _audioErrors ??= player.errorStream.listen((_) {
        if (mounted) setState(() => _message = 'Pemutaran audio terputus.');
      });
      await player.setUrl(uri.toString());
      if (!mounted) return;
      setState(() => _playing = verse);
      unawaited(
        player.play().catchError((Object error) {
          if (mounted) setState(() => _message = 'Audio belum dapat diputar.');
        }),
      );
    } catch (_) {
      if (mounted) setState(() => _message = 'Audio belum dapat dimuat.');
    } finally {
      if (mounted) setState(() => _audioLoading = false);
    }
  }

  @override
  void dispose() {
    unawaited(_audioErrors?.cancel());
    unawaited(_player?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: Column(
      children: [
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilterChip(
              label: const Text('Tafsir'),
              selected: _showTafsir,
              onSelected: (value) => setState(() {
                _showTafsir = value;
                if (value) {
                  _tafsir ??= widget.content.load(
                    number: widget.number,
                    tafsir: true,
                  );
                }
              }),
            ),
            DropdownButton<String>(
              value: _qari,
              items: [
                for (final q in const [
                  ('01', 'Al-Juhany'),
                  ('02', 'Al-Qasim'),
                  ('03', 'As-Sudais'),
                  ('04', 'Ibrahim Al-Dossari'),
                  ('05', 'Al-Afasi'),
                  ('06', 'Yasser Al-Dosari'),
                ])
                  DropdownMenuItem(value: q.$1, child: Text(q.$2)),
              ],
              onChanged: _audioLoading
                  ? null
                  : (value) {
                      if (value == null) return;
                      unawaited(_player?.stop());
                      setState(() {
                        _qari = value;
                        _playing = null;
                      });
                    },
            ),
            if (_playing != null && _player != null)
              StreamBuilder<PlayerState>(
                stream: _player!.playerStateStream,
                builder: (context, snapshot) {
                  final playing =
                      snapshot.data?.playing == true &&
                      snapshot.data?.processingState !=
                          ProcessingState.completed;
                  return IconButton(
                    tooltip: playing ? 'Jeda' : 'Lanjutkan',
                    icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                    onPressed: () async {
                      final player = _player!;
                      try {
                        if (playing) {
                          await player.pause();
                        } else {
                          if (player.processingState ==
                              ProcessingState.completed) {
                            await player.seek(Duration.zero);
                          }
                          await player.play();
                        }
                      } catch (_) {
                        if (mounted) {
                          setState(
                            () => _message = 'Pemutaran audio terputus.',
                          );
                        }
                      }
                    },
                  );
                },
              ),
          ],
        ),
        if (_message != null)
          Padding(padding: const EdgeInsets.all(8), child: Text(_message!)),
        Expanded(
          child: FutureBuilder(
            future: _showTafsir ? _tafsir : _surah,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return Center(
                  child: TextButton(
                    onPressed: () => setState(() {
                      if (_showTafsir) {
                        _tafsir = widget.content.load(
                          number: widget.number,
                          tafsir: true,
                        );
                      } else {
                        _surah = widget.content.load(number: widget.number);
                      }
                    }),
                    child: Text(studyError(snapshot.error!)),
                  ),
                );
              }
              final envelope = snapshot.requireData as Map<String, dynamic>;
              final entries =
                  (envelope[_showTafsir ? 'tafsir' : 'ayat'] as List)
                      .cast<Map<String, dynamic>>();
              final start =
                  (_jump ?? 1).clamp(1, entries.isEmpty ? 1 : entries.length) -
                  1;
              return Column(
                children: [
                  if (!_showTafsir)
                    Wrap(
                      children: [
                        TextButton.icon(
                          onPressed: _audioLoading
                              ? null
                              : () => _play(envelope['audioFull'] as Map?, 0),
                          icon: const Icon(Icons.headphones),
                          label: const Text('Putar surat'),
                        ),
                        if (_bookmark != null &&
                            _bookmark! > 0 &&
                            _bookmark! <= entries.length)
                          TextButton(
                            onPressed: () => setState(
                              () => _jump = _jump == null ? _bookmark : null,
                            ),
                            child: Text(
                              _jump == null
                                  ? 'Lanjut ayat $_bookmark'
                                  : 'Dari awal',
                            ),
                          ),
                      ],
                    ),
                  Expanded(
                    child: ListView.builder(
                      key: ValueKey((_showTafsir, start)),
                      itemCount: entries.length - start,
                      itemBuilder: (context, index) {
                        final verse = entries[index + start];
                        if (_showTafsir) {
                          return ListTile(
                            title: Text('Ayat ${verse['ayat']}'),
                            subtitle: Text(verse['teks'] as String? ?? ''),
                          );
                        }
                        final number = verse['nomorAyat'] as int;
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Expanded(child: Text('Ayat $number')),
                                  IconButton(
                                    onPressed: _audioLoading
                                        ? null
                                        : () => _play(
                                            verse['audio'] as Map?,
                                            number,
                                          ),
                                    icon: const Icon(Icons.play_circle_outline),
                                    tooltip: 'Putar ayat $number',
                                  ),
                                  IconButton(
                                    onPressed: _savingBookmark
                                        ? null
                                        : () => _mark(number),
                                    icon: Icon(
                                      number == _bookmark
                                          ? Icons.bookmark
                                          : Icons.bookmark_border,
                                    ),
                                    tooltip: 'Simpan ayat $number',
                                  ),
                                ],
                              ),
                              Text(
                                verse['teksArab'] as String? ?? '',
                                textDirection: TextDirection.rtl,
                                style: Theme.of(context).textTheme.headlineSmall
                                    ?.copyWith(height: 1.7),
                              ),
                              Text(verse['teksLatin'] as String? ?? ''),
                              const SizedBox(height: 6),
                              Text(verse['teksIndonesia'] as String? ?? ''),
                              const Divider(),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    ),
  );
}
