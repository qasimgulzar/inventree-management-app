import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:photosync/server_registry.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('migrates legacy base_url + auth_token into one active server', () async {
    SharedPreferences.setMockInitialValues({
      'base_url': 'https://inventree.example.com/',
      'auth_token': 'Token abc123',
      'username': 'alice',
    });

    final registry = await ServerRegistry.load();

    expect(registry.servers, hasLength(1));
    expect(registry.servers.single.baseUrl, 'https://inventree.example.com');
    expect(registry.servers.single.token, 'abc123');
    expect(registry.activeUrl, 'https://inventree.example.com');
    expect(registry.knownHosts, ['https://inventree.example.com']);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('base_url'), isNull);
    expect(prefs.getString('auth_token'), isNull);
    expect(prefs.getString('username'), isNull);
    expect(prefs.getString(ServerRegistry.storageKey), isNotNull);
  });

  test('migrates an address without a token as a known host only', () async {
    SharedPreferences.setMockInitialValues({
      'base_url': 'https://only-host.example.com',
    });

    final registry = await ServerRegistry.load();

    expect(registry.servers, isEmpty);
    expect(registry.activeUrl, isEmpty);
    expect(registry.knownHosts, ['https://only-host.example.com']);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('base_url'), isNull);
  });

  test('upsert normalizes, dedupes by address, and picks a first active',
      () async {
    SharedPreferences.setMockInitialValues({});
    final registry = await ServerRegistry.load();

    await registry.upsert(SavedServer(
        baseUrl: 'https://a.example.com/', token: 'Token one'));
    expect(registry.servers.single.baseUrl, 'https://a.example.com');
    expect(registry.servers.single.token, 'one');
    expect(registry.activeUrl, 'https://a.example.com');

    await registry.upsert(SavedServer(
        baseUrl: 'https://a.example.com', token: 'two'));
    expect(registry.servers, hasLength(1));
    expect(registry.servers.single.token, 'two');
    expect(registry.knownHosts, ['https://a.example.com']);

    await registry.upsert(
        const SavedServer(baseUrl: 'https://b.example.com', token: 'three'));
    expect(registry.servers, hasLength(2));
    // Existing active server is kept when adding another.
    expect(registry.activeUrl, 'https://a.example.com');
    expect(registry.knownHosts, containsAll(
        ['https://a.example.com', 'https://b.example.com']));
  });

  test('upsert ignores empty address or token', () async {
    SharedPreferences.setMockInitialValues({});
    final registry = await ServerRegistry.load();

    await registry.upsert(const SavedServer(baseUrl: '', token: 'x'));
    await registry.upsert(
        const SavedServer(baseUrl: 'https://a.example.com', token: '  '));

    expect(registry.servers, isEmpty);
    expect(registry.knownHosts, isEmpty);
  });

  test('activate switches to saved servers only', () async {
    SharedPreferences.setMockInitialValues({});
    final registry = await ServerRegistry.load();
    await registry.upsert(
        const SavedServer(baseUrl: 'https://a.example.com', token: 'one'));
    await registry.upsert(
        const SavedServer(baseUrl: 'https://b.example.com', token: 'two'));

    await registry.activate('https://b.example.com/');
    expect(registry.activeUrl, 'https://b.example.com');

    await registry.activate('https://unknown.example.com');
    expect(registry.activeUrl, 'https://b.example.com');
  });

  test('remove keeps the address suggestion and falls back to the next server',
      () async {
    SharedPreferences.setMockInitialValues({});
    final registry = await ServerRegistry.load();
    await registry.upsert(
        const SavedServer(baseUrl: 'https://a.example.com', token: 'one'));
    await registry.upsert(
        const SavedServer(baseUrl: 'https://b.example.com', token: 'two'));

    await registry.remove('https://a.example.com');

    expect(registry.servers.single.baseUrl, 'https://b.example.com');
    expect(registry.activeUrl, 'https://b.example.com');
    expect(registry.knownHosts, contains('https://a.example.com'));

    await registry.remove('https://b.example.com');
    expect(registry.servers, isEmpty);
    expect(registry.activeUrl, isEmpty);
    expect(registry.knownHosts, hasLength(2));
  });

  test('corrupt stored JSON loads an empty registry', () async {
    SharedPreferences.setMockInitialValues({
      ServerRegistry.storageKey: 'not-json{',
    });

    final registry = await ServerRegistry.load();

    expect(registry.servers, isEmpty);
    expect(registry.knownHosts, isEmpty);
    expect(registry.activeUrl, isEmpty);
    // It rewrites a valid (empty) blob so later loads are clean.
    final prefs = await SharedPreferences.getInstance();
    expect(
      jsonDecode(prefs.getString(ServerRegistry.storageKey)!)['servers'],
      isEmpty,
    );
  });

  test('fromJson drops duplicates and repairs a stale activeUrl', () async {
    final registry = ServerRegistry.fromJson({
      'servers': [
        {'url': 'https://a.example.com/', 'token': ' Token one '},
        {'url': 'https://a.example.com', 'token': 'other'},
        {'url': '', 'token': 'missing-url'},
        {'url': 'https://b.example.com', 'token': ''},
      ],
      'knownHosts': ['https://a.example.com/', 'https://c.example.com'],
      'activeUrl': 'https://gone.example.com',
    });

    expect(registry.servers, hasLength(1));
    expect(registry.servers.single.token, 'one');
    expect(registry.activeUrl, 'https://a.example.com');
    expect(registry.knownHosts,
        ['https://a.example.com', 'https://c.example.com']);
  });

  test('changes persist across load()', () async {
    SharedPreferences.setMockInitialValues({});
    final registry = await ServerRegistry.load();
    await registry.upsert(
        const SavedServer(baseUrl: 'https://a.example.com', token: 'one'));
    await registry.upsert(
        const SavedServer(baseUrl: 'https://b.example.com', token: 'two'));
    await registry.rememberHost('https://c.example.com');
    await registry.activate('https://b.example.com');
    await registry.remove('https://a.example.com');

    final reloaded = await ServerRegistry.load();

    expect(reloaded.servers.single.baseUrl, 'https://b.example.com');
    expect(reloaded.servers.single.token, 'two');
    expect(reloaded.activeUrl, 'https://b.example.com');
    expect(reloaded.knownHosts, containsAll([
      'https://a.example.com',
      'https://b.example.com',
      'https://c.example.com',
    ]));
  });
}
