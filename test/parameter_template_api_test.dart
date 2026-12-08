import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:photosync/api.dart';
import 'package:photosync/settings.dart';

void main() {
  late HttpServer server;
  late String baseUrl;
  var templates = <Map<String, dynamic>>[];
  var createCount = 0;

  void listen({int createStatus = 200}) {
    server.listen((req) async {
      final res = req.response;
      res.headers.contentType = ContentType.json;
      res.statusCode = 200;
      if (req.method == 'GET' && req.uri.path == '/api/parameter/template/') {
        res.write(jsonEncode(templates));
      } else if (req.method == 'POST' &&
          req.uri.path == '/api/parameter/template/') {
        if (createStatus != 200) {
          res.statusCode = createStatus;
          res.write('{"detail":"Forbidden"}');
        } else {
          final body = jsonDecode(
                  await utf8.decoder.bind(req).join()) as Map<String, dynamic>;
          createCount++;
          final template = {
            'pk': 100 + createCount,
            'name': body['name'],
            'model_type': body['model_type'] ?? 'part',
          };
          templates.add(template);
          res.write(jsonEncode(template));
        }
      } else {
        res.statusCode = 404;
        res.write('{}');
      }
      await res.close();
    });
  }

  Future<void> start({int createStatus = 200}) async {
    templates = <Map<String, dynamic>>[];
    createCount = 0;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    baseUrl = 'http://${server.address.host}:${server.port}';
    listen(createStatus: createStatus);
  }

  tearDown(() => server.close(force: true));

  ParametersApi api() => ParametersApi(AppSettings(baseUrl: baseUrl, token: 't'));

  test('creates only the missing core templates', () async {
    await start();
    templates.add({'pk': 1, 'name': 'Value', 'model_type': 'part'});

    final result = await api().ensureTemplates(ParametersApi.corePartTemplateNames);

    expect(createCount, 2);
    expect(
      result.map((t) => t.name).toSet(),
      containsAll(['Symbol', 'Footprint', 'Value']),
    );
  });

  test('is a no-op when templates exist (case-insensitive)', () async {
    await start();
    for (final name in ['symbol', 'Footprint', 'Value']) {
      templates.add({'pk': 9, 'name': name, 'model_type': 'part'});
    }

    final result = await api().ensureTemplates(ParametersApi.corePartTemplateNames);

    expect(createCount, 0);
    expect(result.length, 3);
  });

  test('tolerates template creation failures', () async {
    await start(createStatus: 403);

    final result = await api().ensureTemplates(ParametersApi.corePartTemplateNames);

    expect(result, isEmpty);
  });
}
