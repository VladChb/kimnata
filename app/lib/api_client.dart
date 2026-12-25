import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'hosted_room.dart';
import 'local_cache.dart';
import 'poll.dart';
import 'quiz.dart';
import 'session_summary.dart';
import 'template.dart';
import 'template_run.dart';
import 'word_cloud.dart';

class ApiException implements Exception {
  const ApiException(this.code);

  final String code;

  @override
  String toString() => code;
}

/// Результат входу або реєстрації.
typedef LoginResult = ({String token, String email});

/// Код бачить власник, а secret знає лише пристрій, який підключається.
typedef StartedPairing = ({String code, String secret});

typedef FoundDevice = ({String name, String platform});

typedef ClaimedDevice = ({String id, String key});

/// HTTP-запити до сервера. Опис: docs/PROTOCOL.md.
class ApiClient {
  ApiClient([http.Client? client, this.cache = const NoCache()])
    : _client = client ?? http.Client();

  final http.Client _client;

  /// Копія списків на випадок, коли сервер недоступний.
  final LocalCache cache;

  Future<LoginResult> register(String url, String email, String password) =>
      _enter('$url/auth/register', email, password);

  Future<LoginResult> login(String url, String email, String password) =>
      _enter('$url/auth/login', email, password);

  /// Перевіряє, що за адресою справді відповідає наш сервер.
  Future<void> checkServer(String url) async {
    final reply = await _send('GET', '$url/health');
    if (reply case {'status': 'ok'}) return;
    throw const ApiException('server_unavailable');
  }

  /// Перевіряє, що токен ще діє. Інакше кидає ApiException('unauthorized').
  Future<void> checkToken(String url, String token) =>
      _send('GET', '$url/auth/me', token: token);

  Future<void> logout(String url, String token) =>
      _send('POST', '$url/auth/logout', token: token);

  Future<StartedPairing> startPairing(
    String url,
    String name,
    String platform,
  ) async {
    final reply = await _send(
      'POST',
      '$url/pairing/start',
      body: {'name': name, 'platform': platform},
    );
    return switch (reply) {
      {'code': final String code, 'secret': final String secret}
          when code.length == 8 =>
        (code: code, secret: secret),
      _ => throw const ApiException('internal_error'),
    };
  }

  /// Показує власнику, який пристрій чекає з цим кодом.
  Future<FoundDevice> lookupDevice(String url, String token, String code) =>
      _sendCode('$url/pairing/lookup', token, code);

  Future<FoundDevice> confirmDevice(String url, String token, String code) =>
      _sendCode('$url/pairing/confirm', token, code);

  /// Повертає null, доки власник не підтвердив код.
  Future<ClaimedDevice?> claimDevice(String url, String secret) async {
    final reply = await _send(
      'POST',
      '$url/pairing/claim',
      body: {'secret': secret},
    );
    return switch (reply) {
      {'status': 'pending'} => null,
      {'deviceId': final String id, 'deviceKey': final String key} => (
        id: id,
        key: key,
      ),
      _ => throw const ApiException('internal_error'),
    };
  }

  Future<void> renameDevice(
    String url,
    String token,
    String deviceId,
    String name,
  ) => _send(
    'PATCH',
    '$url/devices/$deviceId',
    token: token,
    body: {'name': name},
  );

  /// Видаляє пристрій, і його ключ одразу перестає діяти.
  Future<void> removeDevice(String url, String token, String deviceId) =>
      _send('DELETE', '$url/devices/$deviceId', token: token);

  Future<List<Template>> listTemplates(String url, String token) async {
    final reply = await _send('GET', '$url/templates', token: token);
    final templates = _parseTemplates(reply);
    if (templates == null) throw const ApiException('internal_error');
    cache.write('templates', jsonEncode(reply));
    return templates;
  }

  /// Остання завантажена копія або null, якщо її немає.
  List<Template>? cachedTemplates() => _parseTemplates(_readCache('templates'));

  List<Template>? _parseTemplates(Object? reply) => switch (reply) {
    {'templates': final List<Object?> items} => [
      for (final item in items) ?Template.tryParse(item),
    ],
    _ => null,
  };

  /// Створює шаблон, а якщо він уже має номер, замінює.
  Future<void> saveTemplate(String url, String token, Template template) {
    final id = template.id;
    return _send(
      id == null ? 'POST' : 'PUT',
      id == null ? '$url/templates' : '$url/templates/$id',
      token: token,
      body: template.toJson(),
    );
  }

  Future<void> copyTemplate(String url, String token, String id) =>
      _send('POST', '$url/templates/$id/copy', token: token);

  Future<void> saveSchedule(
    String url,
    String token,
    String templateId,
    TemplateSchedule schedule,
  ) => _send(
    'PUT',
    '$url/templates/$templateId/schedule',
    token: token,
    body: schedule.toJson(),
  );

  Future<void> removeTemplate(String url, String token, String id) =>
      _send('DELETE', '$url/templates/$id', token: token);

  /// Журнал шаблону, найновіші запуски перші.
  Future<List<TemplateRun>> listRuns(
    String url,
    String token,
    String templateId,
  ) async {
    final reply = await _send(
      'GET',
      '$url/templates/$templateId/runs',
      token: token,
    );
    if (reply case {'runs': final List<Object?> items}) {
      return [for (final item in items) ?TemplateRun.tryParse(item)];
    }
    throw const ApiException('internal_error');
  }

  Future<List<Quiz>> listQuizzes(String url, String token) async {
    final reply = await _send('GET', '$url/quizzes', token: token);
    final quizzes = _parseQuizzes(reply);
    if (quizzes == null) throw const ApiException('internal_error');
    cache.write('quizzes', jsonEncode(reply));
    return quizzes;
  }

  /// Остання завантажена копія або null, якщо її немає.
  List<Quiz>? cachedQuizzes() => _parseQuizzes(_readCache('quizzes'));

  List<Quiz>? _parseQuizzes(Object? reply) => switch (reply) {
    {'quizzes': final List<Object?> items} => [
      for (final item in items) ?Quiz.tryParse(item),
    ],
    _ => null,
  };

  /// Створює вікторину, а якщо вона вже має номер, замінює.
  Future<void> saveQuiz(String url, String token, Quiz quiz) {
    final id = quiz.id;
    return _send(
      id == null ? 'POST' : 'PUT',
      id == null ? '$url/quizzes' : '$url/quizzes/$id',
      token: token,
      body: quiz.toJson(),
    );
  }

  Future<void> copyQuiz(String url, String token, String id) =>
      _send('POST', '$url/quizzes/$id/copy', token: token);

  Future<void> removeQuiz(String url, String token, String id) =>
      _send('DELETE', '$url/quizzes/$id', token: token);

  /// Відкриває кімнату. Її стан надійде через RoomConnection.
  Future<void> openSession(
    String url,
    String token,
    String quizId,
    RoomSettings settings,
  ) => _send(
    'POST',
    '$url/sessions',
    token: token,
    body: {
      'activity': 'quiz',
      'quizId': quizId,
      'questionCount': settings.questionCount,
      'secondsPerQuestion': settings.secondsPerQuestion,
      'shuffleQuestions': settings.shuffleQuestions,
      'shuffleOptions': settings.shuffleOptions,
      'showNames': settings.showNames,
    },
  );

  /// Відкриває кімнату, якій не потрібна вікторина.
  /// [laps]: лише для «Вгадай малюнок», скільки разів малює кожен.
  /// [topic]: лише для хмари слів. [options]: лише для колеса вибору.
  Future<void> openSimpleSession(
    String url,
    String token,
    String activity, {
    int? laps,
    String? topic,
    List<String>? options,
  }) => _send(
    'POST',
    '$url/sessions',
    token: token,
    body: {
      'activity': activity,
      'laps': ?laps,
      'topic': ?topic,
      'options': ?options,
    },
  );

  /// Минулі вікторини й голосування, найновіші перші.
  Future<List<PastSession>> listSessions(String url, String token) async {
    final reply = await _send('GET', '$url/sessions', token: token);
    if (reply case {'sessions': final List<Object?> items}) {
      return [for (final item in items) ?parsePastSession(item)];
    }
    throw const ApiException('internal_error');
  }

  Future<SessionSummary> loadSummary(
    String url,
    String token,
    String sessionId,
  ) async {
    final reply = await _send(
      'GET',
      '$url/sessions/$sessionId/summary',
      token: token,
    );
    return SessionSummary.tryParse(reply) ??
        (throw const ApiException('internal_error'));
  }

  Future<List<Poll>> loadPolls(
    String url,
    String token,
    String sessionId,
  ) async {
    final reply = await _send(
      'GET',
      '$url/sessions/$sessionId/polls',
      token: token,
    );
    if (reply case {'polls': final List<Object?> items}) {
      return [for (final item in items) ?Poll.tryParse(item)];
    }
    throw const ApiException('internal_error');
  }

  Future<DrawingResult> loadDrawingResult(
    String url,
    String token,
    String sessionId,
  ) async {
    final reply = await _send(
      'GET',
      '$url/sessions/$sessionId/drawing',
      token: token,
    );
    return parseDrawingResult(reply) ??
        (throw const ApiException('internal_error'));
  }

  Future<WordsResult> loadWords(
    String url,
    String token,
    String sessionId,
  ) async {
    final reply = await _send(
      'GET',
      '$url/sessions/$sessionId/words',
      token: token,
    );
    return switch (reply) {
      {'name': final String name, 'words': final Object? words} => (
        name: name,
        words: parseWords(words),
      ),
      _ => throw const ApiException('internal_error'),
    };
  }

  /// Видаляє минулу гру разом з іменами й відповідями учасників.
  Future<void> removeSession(String url, String token, String id) =>
      _send('DELETE', '$url/sessions/$id', token: token);

  /// Чи налаштовано на сервері ключ для ШІ-помічника.
  Future<bool> isAssistantEnabled(String url, String token) async =>
      switch (await _send('GET', '$url/assistant', token: token)) {
        {'enabled': final bool isEnabled} => isEnabled,
        _ => false,
      };

  /// Питання від ШІ. Їх ще не збережено.
  Future<List<QuizQuestion>> suggestQuestions(
    String url,
    String token,
    String topic,
    int count,
  ) async {
    final response = await _fetch(
      'POST',
      '$url/assistant/questions',
      token: token,
      body: {'topic': topic, 'count': count},
      // ШІ думає довше, ніж відповідає база. Сервер чекає на нього 60 с.
      timeout: const Duration(seconds: 70),
    );
    final questions = switch (_decode(response)) {
      {'questions': final List<Object?> items} => [
        for (final item in items) ?QuizQuestion.tryParse(item),
      ],
      _ => const <QuizQuestion>[],
    };
    if (questions.isEmpty) throw const ApiException('assistant_failed');
    return questions;
  }

  /// Байти, а не текст: так зберігається позначка кодування для Excel.
  Future<Uint8List> downloadCsv(
    String url,
    String token,
    String sessionId,
  ) async {
    final response = await _fetch(
      'GET',
      '$url/sessions/$sessionId/csv',
      token: token,
    );
    return response.bodyBytes;
  }

  Future<FoundDevice> _sendCode(String url, String token, String code) async {
    final reply = await _send('POST', url, token: token, body: {'code': code});
    return switch (reply) {
      {'name': final String name, 'platform': final String platform} => (
        name: name,
        platform: platform,
      ),
      _ => throw const ApiException('internal_error'),
    };
  }

  Future<LoginResult> _enter(String url, String email, String password) async {
    final reply = await _send(
      'POST',
      url,
      body: {'email': email, 'password': password},
    );
    return switch (reply) {
      {'token': final String token, 'user': {'email': final String email}} => (
        token: token,
        email: email,
      ),
      _ => throw const ApiException('internal_error'),
    };
  }

  Future<Object?> _send(
    String method,
    String url, {
    String? token,
    Map<String, Object>? body,
  }) async => _decode(await _fetch(method, url, token: token, body: body));

  /// Повертає лише успішну відповідь, інакше кидає ApiException.
  Future<http.Response> _fetch(
    String method,
    String url, {
    String? token,
    Map<String, Object>? body,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final request = http.Request(method, Uri.parse(url));
    if (token != null) request.headers['authorization'] = 'Bearer $token';
    if (body != null) {
      request.headers['content-type'] = 'application/json';
      request.body = jsonEncode(body);
    }

    final http.Response response;
    try {
      response = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(timeout);
    } on TimeoutException {
      throw const ApiException('server_unavailable');
    } on http.ClientException {
      throw const ApiException('server_unavailable');
    }

    if (response.statusCode < 300) return response;
    throw ApiException(switch (_decode(response)) {
      {'error': final String code} => code,
      _ => 'internal_error',
    });
  }

  Object? _readCache(String name) {
    final json = cache.read(name);
    try {
      return json == null ? null : jsonDecode(json);
    } on FormatException {
      return null;
    }
  }

  Object? _decode(http.Response response) {
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      // Відповідь без вмісту або не від нашого сервера.
      return null;
    }
  }
}
