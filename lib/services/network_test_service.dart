import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:dart_ping/dart_ping.dart';
import 'package:connectivity_plus/connectivity_plus.dart';

class NetworkTestService {
  // Singleton
  static final NetworkTestService _instance = NetworkTestService._internal();
  factory NetworkTestService() => _instance;
  NetworkTestService._internal();

  // Controle de cancelamento
  bool _isCancelled = false;

  void cancelTests() {
    _isCancelled = true;
  }

  // --- 0. DETECÇÃO DE TIPO DE CONECTIVIDADE ---
  /// Retorna o tipo de conexão ativa do dispositivo
  /// Retorna: "Ethernet", "WiFi", "Dados Móveis", "Bluetooth" ou "Desconectado"
  Future<String> getActiveConnectionType() async {
    try {
      final connectivity = Connectivity();
      final result = await connectivity.checkConnectivity();

      if (result.isEmpty) {
        return "Desconectado";
      }

      // Se houver múltiplas conexões, retorna a de maior prioridade
      // Ordem de prioridade: Ethernet > WiFi > Dados Móveis > Bluetooth
      if (result.contains(ConnectivityResult.ethernet)) {
        return "Ethernet";
      } else if (result.contains(ConnectivityResult.wifi)) {
        return "WiFi";
      } else if (result.contains(ConnectivityResult.mobile)) {
        return "Dados Móveis";
      } else if (result.contains(ConnectivityResult.bluetooth)) {
        return "Bluetooth";
      } else {
        return "Desconectado";
      }
    } catch (e) {
      if (kDebugMode) print("Erro ao detectar conectividade: $e");
      return "Erro";
    }
  }

  /// Stream que monitora mudanças de conectividade em tempo real
  Stream<String> get connectionTypeStream {
    final connectivity = Connectivity();
    return connectivity.onConnectivityChanged.map((result) {
      if (result.isEmpty) {
        return "Desconectado";
      }
      if (result.contains(ConnectivityResult.ethernet)) {
        return "Ethernet";
      } else if (result.contains(ConnectivityResult.wifi)) {
        return "WiFi";
      } else if (result.contains(ConnectivityResult.mobile)) {
        return "Dados Móveis";
      } else if (result.contains(ConnectivityResult.bluetooth)) {
        return "Bluetooth";
      } else {
        return "Desconectado";
      }
    }).distinct(); // Evita emitir eventos duplicados
  }

  Future<int> testLatency({String host = '8.8.8.8'}) async {
    _isCancelled = false;
    // Tenta pingar o Cloudflare DNS (1.1.1.1) ou Google (8.8.8.8)
    final ping = Ping(host, count: 5);
    int totalTime = 0;
    int successCount = 0;

    try {
      await for (final PingData data in ping.stream) {
        if (_isCancelled) return 0;
        if (data.response != null && data.response!.time != null) {
          totalTime += data.response!.time!.inMilliseconds;
          successCount++;
        }
      }
    } catch (e) {
      if (kDebugMode) print("Erro no ping: $e");
      return -1;
    }

    if (successCount == 0) return -1;
    return (totalTime / successCount).round();
  }

  // --- 2. DOWNLOAD ENGINE (MULTI-THREAD / PARALELO) ---
  // Isso simula o comportamento do Fast.com/Ookla abrindo várias conexões
  Future<void> startCustomDownloadTest({
    required Function(double currentMbps, double progress) onProgress,
    required Function(double finalMbps) onDone,
    required Function(String) onError,
  }) async {
    _isCancelled = false;
    final client = http.Client();

    // CONFIGURAÇÃO TURBO:
    // 3 conexões simultâneas baixando 10MB cada = 30MB Total.
    // Isso garante que usamos o máximo da banda disponível.
    const int concurrentConnections = 3;
    const int bytesPerConnection = 10000000;
    const int totalBytesTarget = bytesPerConnection * concurrentConnections;

    List<int> bytesReceivedPerWorker = List.filled(concurrentConnections, 0);
    final stopwatch = Stopwatch()..start();

    // Completer para saber quando todos terminaram
    final List<Completer<void>> workers =
        List.generate(concurrentConnections, (_) => Completer());

    // Função do "Trabalhador" individual
    void startWorker(int workerId) async {
      try {
        // Adiciona workerId na URL para evitar cache
        final url = Uri.parse(
            'https://speed.cloudflare.com/__down?bytes=$bytesPerConnection&worker=$workerId');
        final request = http.Request('GET', url);
        final response = await client.send(request);

        if (response.statusCode != 200) {
          throw Exception("HTTP ${response.statusCode}");
        }

        response.stream.listen(
          (chunk) {
            if (_isCancelled) return;

            bytesReceivedPerWorker[workerId] =
                bytesReceivedPerWorker[workerId] + chunk.length;

            // Calcula o total acumulado de todos os workers
            int totalBytesNow = bytesReceivedPerWorker.reduce((a, b) => a + b);

            // Atualiza UI
            final durationSeconds = stopwatch.elapsedMilliseconds / 1000.0;
            if (durationSeconds > 0) {
              double currentMbps =
                  (totalBytesNow * 8 / durationSeconds) / 1000000.0;
              double progress = totalBytesNow / totalBytesTarget;

              // Limita o progresso visual a 1.0 (100%)
              if (progress > 1.0) progress = 1.0;

              // Microtask para performance
              Future.microtask(() => onProgress(currentMbps, progress));
            }
          },
          onDone: () {
            if (!workers[workerId].isCompleted) workers[workerId].complete();
          },
          onError: (e) {
            if (!workers[workerId].isCompleted)
              workers[workerId].completeError(e);
          },
          cancelOnError: true,
        );
      } catch (e) {
        if (!workers[workerId].isCompleted) workers[workerId].completeError(e);
      }
    }

    try {
      print("Iniciando Download Turbo ($concurrentConnections threads)...");

      // Inicia todos os workers
      for (int i = 0; i < concurrentConnections; i++) {
        startWorker(i);
      }

      // Espera todos terminarem
      await Future.wait(workers.map((c) => c.future));

      stopwatch.stop();
      client.close();

      if (!_isCancelled) {
        int totalBytesFinal = bytesReceivedPerWorker.reduce((a, b) => a + b);
        final durationSeconds = stopwatch.elapsedMilliseconds / 1000.0;
        double finalMbps = (totalBytesFinal * 8 / durationSeconds) / 1000000.0;

        print("Download Finalizado: ${finalMbps.toStringAsFixed(2)} Mbps");
        onDone(finalMbps);
      }
    } catch (e) {
      if (!_isCancelled) onError("Erro Conexão: $e");
    } finally {
      client.close();
    }
  }

  // --- 3. UPLOAD ENGINE (MULTI-THREAD / PARALELO) ---
  Future<void> startCustomUploadTest({
    required Function(double currentMbps, double progress) onProgress,
    required Function(double finalMbps) onDone,
    required Function(String) onError,
  }) async {
    _isCancelled = false;
    final client = http.Client();

    // 2 conexões simultâneas de 5MB cada = 10MB Upload Total
    const int concurrentConnections = 2;
    const int bytesPerConn = 5 * 1024 * 1024;
    const int totalBytesTarget = bytesPerConn * concurrentConnections;
    const int chunkSize = 64 * 1024;

    List<int> bytesSentPerWorker = List.filled(concurrentConnections, 0);
    final stopwatch = Stopwatch()..start();
    final List<Completer<void>> workers =
        List.generate(concurrentConnections, (_) => Completer());

    void startWorker(int workerId) async {
      try {
        final url =
            Uri.parse('https://speed.cloudflare.com/__up?worker=$workerId');

        // Gera chunks sob demanda
        List<List<int>> chunks = List.generate(
            bytesPerConn ~/ chunkSize, (_) => List<int>.filled(chunkSize, 101));
        final stream = Stream.fromIterable(chunks);

        final request = http.StreamedRequest('POST', url);
        request.contentLength = bytesPerConn;

        stream.transform(
          StreamTransformer<List<int>, List<int>>.fromHandlers(
            handleData: (data, sink) {
              if (_isCancelled) {
                sink.close();
                return;
              }

              bytesSentPerWorker[workerId] += data.length;
              sink.add(data);

              int totalBytesNow = bytesSentPerWorker.reduce((a, b) => a + b);
              final durationSeconds = stopwatch.elapsedMilliseconds / 1000.0;

              if (durationSeconds > 0) {
                double currentMbps =
                    (totalBytesNow * 8 / durationSeconds) / 1000000.0;
                double progress = totalBytesNow / totalBytesTarget;
                if (progress > 1.0) progress = 1.0;
                Future.microtask(() => onProgress(currentMbps, progress));
              }
            },
          ),
        ).listen(
          (chunk) => request.sink.add(chunk),
          onDone: () => request.sink.close(),
          onError: (e) => request.sink.addError(e),
          cancelOnError: true,
        );

        await client.send(request);
        if (!workers[workerId].isCompleted) workers[workerId].complete();
      } catch (e) {
        // Upload costuma falhar se a internet cair, ignoramos erros parciais se o outro worker completar
        if (kDebugMode) print("Erro worker $workerId: $e");
        if (!workers[workerId].isCompleted) workers[workerId].completeError(e);
      }
    }

    try {
      print("Iniciando Upload Turbo...");
      for (int i = 0; i < concurrentConnections; i++) {
        startWorker(i);
      }

      await Future.wait(workers.map((c) => c.future));
      stopwatch.stop();

      int totalBytesFinal = bytesSentPerWorker.reduce((a, b) => a + b);
      final durationSeconds = stopwatch.elapsedMilliseconds / 1000.0;
      double finalMbps = (totalBytesFinal * 8 / durationSeconds) / 1000000.0;

      print("Upload Finalizado: ${finalMbps.toStringAsFixed(2)} Mbps");
      onDone(finalMbps);
    } catch (e) {
      if (!_isCancelled) onError("Erro Upload: $e");
    } finally {
      client.close();
    }
  }
}
