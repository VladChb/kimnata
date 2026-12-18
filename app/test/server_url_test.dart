import 'package:flutter_test/flutter_test.dart';
import 'package:kimnata/server_url.dart';

void main() {
  test('локальна адреса й https дозволені, зайвий шлях відкидається', () {
    expect(
      parseServerUrl(' http://192.168.0.229:3000/health '),
      'http://192.168.0.229:3000',
    );
    expect(parseServerUrl('http://10.0.2.2:3000'), 'http://10.0.2.2:3000');
    expect(parseServerUrl('http://172.16.0.1'), 'http://172.16.0.1');
    expect(parseServerUrl('http://localhost:3000'), 'http://localhost:3000');
    expect(parseServerUrl('https://example.com/a'), 'https://example.com');
  });

  test('пароль не піде відкрито через інтернет', () {
    for (final text in [
      '',
      'abc',
      '192.168.0.229:3000',
      'ftp://192.168.0.229',
      'http://example.com',
      'http://8.8.8.8:3000',
      'http://172.32.0.1',
      'http://192.168.0.1.example.com',
    ]) {
      expect(parseServerUrl(text), isNull, reason: text);
    }
  });
}
