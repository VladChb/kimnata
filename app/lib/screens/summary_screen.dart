import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../account.dart';
import '../api_client.dart';
import '../error_text.dart';
import '../file_saver.dart';
import '../session_summary.dart';

/// Підсумок групи: переможці, найважчі питання та таблиця CSV.
class SummaryScreen extends StatefulWidget {
  const SummaryScreen({
    super.key,
    required this.api,
    required this.session,
    required this.sessionId,
    this.save = saveCsvFile,
  });

  final ApiClient api;
  final Session session;

  /// Номер зіграної кімнати.
  final String sessionId;

  /// У тестах замінює системне вікно збереження.
  final Future<bool> Function(String name, Uint8List bytes) save;

  @override
  State<SummaryScreen> createState() => _SummaryScreenState();
}

class _SummaryScreenState extends State<SummaryScreen> {
  /// null, доки підсумок не завантажено.
  SessionSummary? _summary;
  String? _message;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final Session(:serverUrl, :token) = widget.session;
    String? message;
    SessionSummary? summary;
    try {
      summary = await widget.api.loadSummary(
        serverUrl,
        token,
        widget.sessionId,
      );
    } on ApiException catch (exception) {
      message = 'Помилка: ${errorText(exception.code)}';
    }
    if (!mounted) return;
    setState(() {
      _summary = summary;
      _message = message;
    });
  }

  Future<void> _saveCsv(SessionSummary summary) async {
    setState(() => _isSaving = true);
    final Session(:serverUrl, :token) = widget.session;
    String? message;
    try {
      final bytes = await widget.api.downloadCsv(serverUrl, token, summary.id);
      final isSaved = await widget.save(summary.fileName, bytes);
      message = isSaved ? 'Таблицю збережено' : null;
    } on ApiException catch (exception) {
      message = 'Помилка: ${errorText(exception.code)}';
    } on FileSystemException {
      message = 'Не вдалося записати файл. Можливо, його відкрито в Excel';
    } on PlatformException {
      message = 'Не вдалося записати файл';
    }
    if (!mounted) return;
    setState(() {
      _isSaving = false;
      _message = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final summary = _summary;
    final message = _message;
    return Scaffold(
      appBar: AppBar(title: Text(summary?.name ?? 'Підсумок')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            if (summary != null)
              ..._buildSummary(summary)
            else if (message == null)
              const Center(child: CircularProgressIndicator())
            else
              TextButton(
                onPressed: _load,
                child: const Text('Спробувати ще раз'),
              ),
            if (message != null) ...[
              const SizedBox(height: 16),
              Text(message, textAlign: TextAlign.center),
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _buildSummary(SessionSummary summary) {
    final texts = Theme.of(context).textTheme;
    final total = summary.participants.length;
    return [
      Text(
        'Учасників: $total, питань: ${summary.questions.length}, '
        'правильних відповідей: ${summary.correctPercent}%',
      ),
      const SizedBox(height: 16),
      FilledButton(
        onPressed: _isSaving ? null : () => _saveCsv(summary),
        child: const Text('Зберегти CSV'),
      ),
      const SizedBox(height: 24),
      Text('Рейтинг', style: texts.titleMedium),
      for (final (:name, :score, :place) in summary.participants)
        ListTile(
          contentPadding: EdgeInsets.zero,
          // Кубок мають перші три місця.
          leading: Icon(
            place <= 3 ? Icons.emoji_events : Icons.person,
            color: switch (place) {
              1 => const Color(0xFFFFC04D),
              2 => const Color(0xFFCFC4E8),
              3 => const Color(0xFFF0765A),
              _ => null,
            },
          ),
          title: Text('$place. $name'),
          trailing: Text('$score', style: texts.titleMedium),
        ),
      const SizedBox(height: 24),
      Text('Питання, від найважчого', style: texts.titleMedium),
      for (final (:text, :correctAnswer, :correctCount) in summary.hardestFirst)
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(text),
          subtitle: Text('Відповідь: $correctAnswer'),
          trailing: Text('$correctCount з $total', style: texts.titleMedium),
        ),
    ];
  }
}
