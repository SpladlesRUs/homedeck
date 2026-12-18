import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/platform/steamgriddb_credentials.dart';

// Synthetic test value; never a live credential. No native vault is invoked.
const synthetic = '0123456789abcdef0123456789abcdef';

class MemoryCredentials implements CoverCredentials {
  String? value = synthetic;
  int reads = 0;
  @override
  Future<String?> read() async {
    reads++;
    return value;
  }

  @override
  Future<void> write(String v) async {
    value = v;
  }

  @override
  Future<void> remove() async {
    value = null;
  }
}

class Headers extends Fake implements HttpHeaders {
  final values = <String, String>{};
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    values[name] = '$value';
  }

  @override
  String? value(String name) => values[name];
}

class Response extends Stream<List<int>> implements HttpClientResponse {
  Response(this.bytes, {this.statusCode = 200, this.contentLength = -1});
  final List<List<int>> bytes;
  @override
  final int statusCode;
  @override
  final int contentLength;
  @override
  final Headers headers = Headers();
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream.fromIterable(bytes).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class Request extends Fake implements HttpClientRequest {
  Request(this.response);
  final Response response;
  @override
  final Headers headers = Headers();
  bool redirects = true;
  @override
  set followRedirects(bool value) {
    redirects = value;
  }

  @override
  Future<HttpClientResponse> close() async => response;
}

class Client extends Fake implements HttpClient {
  final responses = <Response>[];
  final requests = <(Uri, Request)>[];
  @override
  set connectionTimeout(Duration? value) {}
  @override
  set autoUncompress(bool value) {}
  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    final r = Request(responses.removeAt(0));
    requests.add((url, r));
    return r;
  }

  @override
  void close({bool force = false}) {}
  void json(List<Object> data) => responses.add(
    Response([
      utf8.encode(jsonEncode({'success': true, 'data': data})),
    ]),
  );
}

class SlowClient extends Client {
  final started = Completer<void>();
  final result = Completer<HttpClientRequest>();
  @override
  Future<HttpClientRequest> getUrl(Uri url) {
    started.complete();
    return result.future;
  }

  void fail() =>
      result.completeError(SocketException('synthetic failure $synthetic'));
  void completeBytes(List<int> bytes) =>
      result.complete(Request(Response([bytes])));
  void complete(List<Object> data) => result.complete(
    Request(
      Response([
        utf8.encode(jsonEncode({'success': true, 'data': data})),
      ]),
    ),
  );
}
