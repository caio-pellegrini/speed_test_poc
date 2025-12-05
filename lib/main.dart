import 'package:flutter/material.dart';
import 'package:speed_test_poc/services/network_test_service_.dart';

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

  double _downloadRate = 0;
  double _uploadRate = 0;
  int _latency = 0;
  String _status = "Pronto para iniciar";
  bool _isTesting = false;
  double _progress = 0;

  Future<void> _runTest() async {
    setState(() {
      _isTesting = true;
      _status = "Verificando Latência...";
      _downloadRate = 0;
      _uploadRate = 0;
      _latency = 0;
      _progress = 0; // Reinicia barra de progresso
    });

    // 1. Latência
    try {
      final latencyResult = await _service.testLatency();
      setState(() {
        _latency = latencyResult;
        _status = "Baixando (Cloudflare)...";
      });
    } catch (e) {
      setState(() => _status = "Erro Latência: $e");
    }

    // 2. Download Próprio (Custom Engine)
    await _service.startCustomDownloadTest(
      onProgress: (mbps, percent) {
        setState(() {
          _downloadRate = mbps; // Atualiza o numerozao
          _progress =
              percent; // Atualiza a barrinha (se tiver LinearProgressIndicator(value: _progress))
          _status = "Baixando: ${(percent * 100).toStringAsFixed(0)}%";
        });
      },
      onDone: (finalMbps) {
        setState(() {
          _downloadRate = finalMbps;
          _status = "Testando Upload (Simulado)...";
          _progress = 0;
        });

        // 3. Inicia Upload Simulado (Opcional)
        _runUploadPhase();
      },
      onError: (msg) {
        setState(() {
          _status = "Erro: $msg";
          _isTesting = false;
        });
      },
    );
  }

  void _runUploadPhase() {
    _service.startCustomUploadTest(
      onProgress: (mbps, percent) {
        setState(() {
          _uploadRate = mbps;
          _progress = percent;
          _status = "Enviando: ${(percent * 100).toStringAsFixed(0)}%";
        });
      },
      onDone: (finalMbps) {
        setState(() {
          _uploadRate = finalMbps;
          _status = "Diagnóstico Completo";
          _isTesting = false;
          _progress = 0;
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
          title: const Text("Diagnóstico de Rede - Totem"),
          backgroundColor: Colors.blueAccent,
        ),
        body: Padding(
            padding: const EdgeInsets.all(20.0),
            child: Column(
              children: [
                Card(
                  elevation: 4,
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        const Icon(Icons.speed,
                            size: 60, color: Colors.blueAccent),
                        const SizedBox(height: 10),
                        Text(_status,
                            style: const TextStyle(
                                fontSize: 18, fontWeight: FontWeight.bold)),
                        if (_isTesting) ...[
                          const SizedBox(height: 20),
                          const LinearProgressIndicator(),
                        ]
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Expanded(
                  child: GridView.count(
                      crossAxisCount: 2,
                      crossAxisSpacing: 10,
                      mainAxisSpacing: 10,
                      children: [
                        _buildMetricCard(
                            "Download",
                            "${_downloadRate.toStringAsFixed(2)} Mbps",
                            Icons.download,
                            Colors.green),
                        _buildMetricCard(
                            "Upload",
                            "${_uploadRate.toStringAsFixed(2)} Mbps",
                            Icons.upload,
                            Colors.orange),
                        _buildMetricCard("Latência (Ping)", "$_latency ms",
                            Icons.network_check, Colors.purple),
                        _buildMetricCard(
                            "Status VPN",
                            _latency > 0 && _latency < 100
                                ? "Estável"
                                : "Instável",
                            Icons.vpn_lock,
                            Colors.blueGrey),
                      ]),
                ),
                SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      onPressed: _isTesting ? null : _runTest,
                      style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.blueAccent),
                      child: const Text("INICAR TESTE COMPLETO",
                          style: TextStyle(color: Colors.white)),
                    ))
              ],
            )));
  }

  Widget _buildMetricCard(
      String title, String value, IconData icon, Color color) {
    return Card(
        elevation: 2,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 40, color: color),
            const SizedBox(height: 10),
            Text(title, style: TextStyle(color: Colors.grey[600])),
            const SizedBox(height: 5),
            Text(value,
                style:
                    const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          ],
        ));
  }
}
