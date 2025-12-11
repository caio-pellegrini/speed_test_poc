import 'package:flutter/material.dart';
import 'package:speed_test_poc/services/network_test_service.dart';

void main() {
  runApp(const MaterialApp(home: SpeedTestPage()));
}

class SpeedTestPage extends StatefulWidget {
  const SpeedTestPage({super.key});

  @override
  State<SpeedTestPage> createState() => _SpeedTestPageState();
}

class _SpeedTestPageState extends State<SpeedTestPage> {
  final _service = NetworkTestService();

  // Estado da Tela
  double _downloadRate = 0;
  double _uploadRate = 0;
  int _latency = 0;
  String _status = "Pronto para iniciar";
  double _progress = 0; // 0.0 a 100.0 para exibição
  bool _isTesting = false;
  String _connectionType = "Verificando...";

  @override
  void initState() {
    super.initState();
    _checkConnectionType();
  }

  Future<void> _checkConnectionType() async {
    final connectionType = await _service.getActiveConnectionType();
    setState(() {
      _connectionType = connectionType;
    });
  }

  Future<void> _runTest() async {
    setState(() {
      _isTesting = true;
      _status = "Verificando Latência...";
      _downloadRate = 0;
      _uploadRate = 0;
      _latency = 0;
      _progress = 0;
    });

    // Monitora mudanças de conexão durante o teste
    final connectionSubscription = _service.connectionTypeStream.listen((type) {
      if (mounted) {
        setState(() {
          _connectionType = type;
        });
      }
    });

    // 1. Executa Ping
    try {
      final latencyResult = await _service.testLatency();
      setState(() {
        _latency = latencyResult;
        _status = "Iniciando Download (Cloudflare)...";
      });
    } catch (e) {
      setState(() => _status = "Erro Latência: $e");
    }

    // 2. Executa Download (Custom Engine Multi-Thread)
    await _service.startCustomDownloadTest(
      onProgress: (mbps, percent) {
        setState(() {
          _downloadRate = mbps;
          _progress = percent * 100; // Converte 0.0-1.0 para 0-100
          _status = "Baixando: ${(_progress).toStringAsFixed(0)}%";
        });
      },
      onDone: (finalMbps) async {
        setState(() {
          _downloadRate = finalMbps;
          _status = "Preparando Upload...";
          _progress = 0;
        });

        // Pequena pausa para a UI respirar e o usuário notar a mudança de fase
        await Future.delayed(const Duration(milliseconds: 500));

        // Inicia a fase 3
        _runUploadPhase();
      },
      onError: (msg) {
        setState(() {
          _status = "Erro Download: $msg";
          _isTesting = false;
        });
        connectionSubscription.cancel();
      },
    );

    // Cancela o stream ao final do teste
    connectionSubscription.cancel();
  }

  void _runUploadPhase() {
    setState(() {
      _status = "Iniciando Upload...";
    });

    // 3. Executa Upload (Custom Engine Multi-Thread)
    _service.startCustomUploadTest(
      onProgress: (mbps, percent) {
        setState(() {
          _uploadRate = mbps;
          _progress = percent * 100;
          _status = "Enviando: ${(_progress).toStringAsFixed(0)}%";
        });
      },
      onDone: (finalMbps) {
        setState(() {
          _uploadRate = finalMbps;
          _status = "Diagnóstico Completo";
          _isTesting = false;
          _progress = 100;
        });
      },
      onError: (msg) {
        setState(() {
          _status = "Erro Upload: $msg";
          _isTesting = false;
        });
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[100],
      appBar: AppBar(
        // Atualizei o título para refletir a tecnologia real
        title: const Text("Diagnóstico de Rede - Cloudflare"),
        backgroundColor: Colors.blueAccent,
      ),
      body: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          children: [
            // Card Principal (Status + Progresso)
            Card(
              elevation: 4,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15)),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(25),
                child: Column(
                  children: [
                    if (_isTesting)
                      const Icon(Icons.speed,
                          size: 60, color: Colors.blueAccent)
                    else
                      Icon(Icons.check_circle_outline,
                          size: 60, color: Colors.grey[400]),

                    const SizedBox(height: 15),

                    Text(_status,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.bold)),

                    const SizedBox(height: 20),

                    // Barra de Progresso
                    LinearProgressIndicator(
                      value: _isTesting
                          ? (_progress / 100)
                          : 0, // UI espera 0.0 a 1.0
                      backgroundColor: Colors.grey[200],
                      color: _status.contains("Enviando")
                          ? Colors.orange
                          : Colors.green, // Muda cor no upload
                      minHeight: 10,
                    ),
                    const SizedBox(height: 5),
                    Text("${_progress.toStringAsFixed(1)}%",
                        style: TextStyle(color: Colors.grey[600])),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),

            // Grid de Resultados
            Expanded(
              child: GridView.count(
                crossAxisCount: 2,
                crossAxisSpacing: 15,
                mainAxisSpacing: 15,
                childAspectRatio: 1.1,
                children: [
                  _buildMetricCard(
                      "Download", _downloadRate, Icons.download, Colors.green),
                  _buildMetricCard(
                      "Upload", _uploadRate, Icons.upload, Colors.orange),
                  _buildMetricInfo("Latência", "$_latency ms",
                      Icons.network_check, Colors.purple),
                  _buildMetricInfo("Conexão", _connectionType, Icons.cloud_done,
                      Colors.teal),
                ],
              ),
            ),

            // Botão
            SizedBox(
              width: double.infinity,
              height: 55,
              child: ElevatedButton(
                onPressed: _isTesting ? null : _runTest,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.blueAccent,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
                child: const Text("INICIAR TESTE OFICIAL",
                    style: TextStyle(color: Colors.white, fontSize: 16)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMetricCard(
      String title, double value, IconData icon, Color color) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 35, color: color),
          const SizedBox(height: 8),
          Text(title, style: TextStyle(color: Colors.grey[600], fontSize: 14)),
          const SizedBox(height: 4),
          Text("${value.toStringAsFixed(1)} Mbps",
              style:
                  const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  Widget _buildMetricInfo(
      String title, String value, IconData icon, Color color) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 35, color: color),
          const SizedBox(height: 8),
          Text(title, style: TextStyle(color: Colors.grey[600], fontSize: 14)),
          const SizedBox(height: 4),
          Text(value,
              style:
                  const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }
}
