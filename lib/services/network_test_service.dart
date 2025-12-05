import 'package:flutter_speed_test_plus/flutter_speed_test_plus.dart';
import 'package:dart_ping/dart_ping.dart';

class NetworkTestService {
  // Instância da biblioteca
  final _speedTest = FlutterInternetSpeedTest();

  // Singleton
  static final NetworkTestService _instance = NetworkTestService._internal();
  factory NetworkTestService() => _instance;
  NetworkTestService._internal();

  // --- 1. LATÊNCIA (PING) ---
  Future<int> testLatency({String host = '8.8.8.8'}) async {
    final ping = Ping(host, count: 5);
    int totalTime = 0;
    int successCount = 0;

    try {
      await for (final PingData data in ping.stream) {
        if (data.response != null && data.response!.time != null) {
          totalTime += data.response!.time!.inMilliseconds;
          successCount++;
        }
      }
    } catch (e) {
      print("Erro no ping: $e");
      return -1;
    }

    if (successCount == 0) return -1;
    return (totalTime / successCount).round();
  }

  // --- 2. VELOCIDADE (USANDO FLUTTER_SPEED_TEST_PLUS) ---
  void startFastSpeedTest({
    required Function(double percent, double currentSpeed, bool isDownload)
        onProgress,
    required Function(double downloadSpeed, double uploadSpeed) onCompleted,
    required Function(String errorMessage) onError,
    required Function() onCancel,
  }) {
    // Opcional: _speedTest.cancel(); se precisar limpar estado anterior

    _speedTest.startTesting(
      useFastApi: true, // Usa API do Fast.com

      onStarted: () {
        print("Iniciando teste via Fast.com...");
      },

      onCompleted: (TestResult download, TestResult upload) {
        // CORREÇÃO: Usando .transferRate em vez de .speed
        print(
            "Teste Finalizado. DL: ${download.transferRate}, UL: ${upload.transferRate}");
        onCompleted(download.transferRate, upload.transferRate);
      },

      onProgress: (double percent, TestResult data) {
        final bool isDownload = data.type == TestType.download;

        // CORREÇÃO: Usando .transferRate
        onProgress(percent, data.transferRate, isDownload);
      },

      onError: (String errorMessage, String speedTestError) {
        print("Erro: $errorMessage | $speedTestError");
        onError("$errorMessage ($speedTestError)");
      },

      onDownloadComplete: (TestResult data) {
        // CORREÇÃO: Usando .transferRate
        print("Download concluído: ${data.transferRate} ${data.unit}");
      },

      onUploadComplete: (TestResult data) {
        // CORREÇÃO: Usando .transferRate
        print("Upload concluído: ${data.transferRate} ${data.unit}");
      },

      onCancel: () {
        onCancel();
      },
    );
  }

  void cancelTest() {
    // Tenta cancelar se a biblioteca permitir nessa versão,
    // ou apenas ignoramos na UI.
  }
}
