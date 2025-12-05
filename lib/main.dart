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
  double _progress = 0; // 0.0 a 100.0
  bool _isTesting = false;

  Future<void> _runTest() async {
    setState(() {
      _isTesting = true;
      _status = "Verificando Latência...";
      _downloadRate = 0;
      _uploadRate = 0;
      _latency = 0;
      _progress = 0;
    });

    // 1. Executa Ping (Mantido pq funcionou bem)
    try {
      final latencyResult = await _service.testLatency();
      setState(() {
        _latency = latencyResult;
        _status = "Iniciando Fast.com...";
      });
    } catch (e) {
      setState(() => _status = "Erro Latência: $e");
    }

    // 2. Executa Speed Test (Nova Biblioteca)
    _service.startFastSpeedTest(
      onProgress: (percent, currentSpeed, isDownload) {
        setState(() {
          _progress = percent; // A lib já manda de 0 a 100

          if (isDownload) {
            _status = "Testando Download...";
            _downloadRate = currentSpeed;
          } else {
            _status = "Testando Upload...";
            _uploadRate = currentSpeed;
            // Mantém o valor final do download visível enquanto testa upload
          }
        });
      },
      onCompleted: (download, upload) {
        setState(() {
          _downloadRate = download;
          _uploadRate = upload;
          _status = "Diagnóstico Completo";
          _isTesting = false;
          _progress = 100;
        });
      },
      onError: (msg) {
        setState(() {
          _status = "Erro: $msg";
          _isTesting = false;
        });
      },
      onCancel: () {
        setState(() {
          _status = "Teste Cancelado";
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
        title: const Text("Diagnóstico de Rede - Fast.com"),
        backgroundColor: Colors.green[700], // Cor do Fast.com (aprox)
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
                      const Icon(Icons.speed, size: 60, color: Colors.green)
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
                          : 0, // Converte 0-100 para 0.0-1.0
                      backgroundColor: Colors.grey[200],
                      color: Colors.green,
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
                  _buildMetricInfo(
                      "VPN",
                      _latency > 0 && _latency < 100 ? "Estável" : "Verificar",
                      Icons.vpn_lock,
                      Colors.blueGrey),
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
                  backgroundColor: Colors.green[700],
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
