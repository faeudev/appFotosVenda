import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'app_config.dart';
import 'elementos_tela.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'tela1.dart';

class Tela4 extends StatefulWidget {
  final String selectedFrame;
  final String imagePath;
  final String? displayUrl;

  const Tela4({super.key, required this.selectedFrame, required this.imagePath, required this.displayUrl});

  @override
  _Tela4State createState() => _Tela4State();
}

class _Tela4State extends State<Tela4> with WidgetsBindingObserver {
  Timer? _timer;
  Timer? _timerAviso;
  bool _showPopup = false; // Controla a exibição do popup
  bool _finalizando = false;

  @override
  void initState() {
    super.initState();

    // Registra este objeto como um observador do ciclo de vida da aplicação
    WidgetsBinding.instance.addObserver(this);

    _startTimer();
  }

  void _startTimer() {
    _cancelarTimers();
    final segundos = AppConfig.instance.tempoQrCode;
    _timer = Timer(Duration(seconds: segundos), _finalizar);

    // Em sessões curtas, deixe o QR Code disponível durante todo o prazo.
    if (segundos > 30) {
      final antecedencia = math.min(30, segundos ~/ 4);
      _timerAviso = Timer(Duration(seconds: segundos - antecedencia), () {
        if (mounted && ModalRoute.of(context)?.isCurrent != false) {
          setState(() => _showPopup = true);
        }
      });
    }
  }

  void _cancelarTimers() {
    _timer?.cancel();
    _timerAviso?.cancel();
  }

  void _finalizar() {
    if (!mounted || _finalizando || ModalRoute.of(context)?.isCurrent == false) return;
    _finalizando = true;
    _cancelarTimers();
    Navigator.of(context).pushAndRemoveUntil(
      PageRouteBuilder<void>(
        pageBuilder: (context, animation, secondaryAnimation) => const Tela1(),
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
      ),
      (_) => false,
    );
  }

  void _resetTimer() {
    setState(() => _showPopup = false);
    _startTimer();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.paused) {
      _cancelarTimers();
      _finalizar();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancelarTimers();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.of(context).size;
    final screenWidth = screenSize.width;
    final screenHeight = screenSize.height;

    return Scaffold(
      body: Stack(
        children: [
          Container(
            constraints: BoxConstraints.expand(),
            // Imagem da tela inteira (fundo + textos + arte do QR Code), definida no painel web
            decoration: BoxDecoration(
              image: DecorationImage(
                image: AppConfig.instance.imagem('tela_final'),
                fit: BoxFit.fill,
                alignment: Alignment.center,
              ),
            ),
            child: Stack(
              //fit: StackFit.expand,
              children: [
                // Foto, QR Code e botão: posição e tamanho vêm do editor do painel
                ElementoTela(
                  elemento: 'foto',
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      border: Border.all(
                        color: Colors.white,
                        width: screenWidth * 0.008, // Borda branca em volta da foto
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withAlpha(80),
                          spreadRadius: screenWidth * 0.01,
                          blurRadius: screenWidth * 0.015,
                          offset: Offset(0, screenHeight * 0.004),
                        ),
                      ],
                    ),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        // Imagem base
                        Image.file(
                          File(widget.imagePath),
                          fit: BoxFit.fill,
                        ),
                        // Moldura sobreposta
                        Image(
                          image: Midia.provider(widget.selectedFrame),
                          fit: BoxFit.fill,
                        ),
                      ],
                    ),
                  ),
                ),

                // QR Code sempre quadrado, no meio do espaço marcado no painel
                ElementoTela(
                  elemento: 'qrcode',
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: widget.displayUrl != null
                          ? Container(
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(screenWidth * 0.01),
                              ),
                              child: QrImageView(
                                data: widget.displayUrl!,
                                version: QrVersions.auto,
                                backgroundColor: Colors.white,
                              ),
                            )
                          : Center(child: CircularProgressIndicator(color: Colors.white)),
                    ),
                  ),
                ),

                BotaoTela(
                  elemento: 'finalizar',
                  texto: 'Finalizar',
                  onPressed: _finalizar,
                ),
              ],
            ),
          ),
          
          // Popup de confirmação
          if (_showPopup)
            Container(
              color: Colors.black.withAlpha(150), // Overlay escuro
              child: Center(
                child: Container(
                  width: screenWidth * 0.6,
                  padding: EdgeInsets.all(screenWidth * 0.02),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(screenWidth * 0.03),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withAlpha(100),
                        blurRadius: 10,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        "Você ainda está aí?",
                        style: TextStyle(
                          fontSize: screenWidth * 0.05,
                          fontWeight: FontWeight.bold,
                          color: AppConfig.instance.corPrimaria,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      SizedBox(height: screenHeight * 0.04),
                      SizedBox(
                        width: double.infinity,
                        height: screenHeight * 0.20,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppConfig.instance.corPrimaria,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(screenWidth * 0.02),
                            ),
                          ),
                          onPressed: () {
                            _resetTimer();
                          },
                          child: Text(
                            "SIM, AINDA ESTOU AQUI",
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: screenWidth * 0.04,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
