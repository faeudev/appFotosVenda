import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:video_player/video_player.dart';

import 'app_config.dart';
import 'evento.dart';
import 'fila_envios.dart';
import 'tela1.dart';
import 'tela3.dart';
import 'tela4.dart';

class Animacao extends StatefulWidget {
  const Animacao({
    super.key,
    required this.selectedFrame,
    required this.imagePath,
    required this.destino,
  });

  final String selectedFrame;
  final String imagePath;
  final DestinoFoto destino;

  @override
  State<Animacao> createState() => _AnimacaoState();
}

class _AnimacaoState extends State<Animacao> with WidgetsBindingObserver {
  final _fila = FilaEnvios.instance;
  VideoPlayerController? _video;
  EnvioFoto? _envio;
  Timer? _limiteDaTela;
  bool _videoPronto = false;
  bool _demorou = false;
  bool _avisoFechado = false;
  bool _saindo = false;
  bool _falhaLocal = false;
  bool? _rotaAtual;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _fila.addListener(_mudouEnvio);
    unawaited(_carregarVideo());
    unawaited(_prepararFoto());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _rotaAtual = ModalRoute.isCurrentOf(context);
    _verificarConclusao();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _verificarConclusao();
  }

  Future<void> _carregarVideo() async {
    final player = Midia.video(AppConfig.instance.video);
    _video = player;
    try {
      await player.initialize();
      if (!mounted) return;
      await player.setLooping(true);
      await player.setVolume(0);
      if (!mounted) return;
      await player.play();
      if (mounted) setState(() => _videoPronto = true);
    } catch (e) {
      debugPrint('Erro ao iniciar o vídeo de processamento: $e');
    }
  }

  Future<void> _prepararFoto() async {
    try {
      final foto = await File(widget.imagePath).readAsBytes();
      final moldura = await Midia.bytes(widget.selectedFrame);
      final jpeg = await compute(_comporFoto, (foto, moldura));
      final envio = await _fila.guardar(widget.destino, jpeg);
      if (!mounted) return;
      setState(() => _envio = envio);
      _limiteDaTela = Timer(const Duration(seconds: 30), () {
        if (mounted) setState(() => _demorou = true);
      });
      _verificarConclusao();
    } catch (e) {
      debugPrint('Não foi possível guardar a foto: $e');
      if (mounted) setState(() => _falhaLocal = true);
    }
  }

  void _mudouEnvio() {
    if (!mounted || _envio == null || _saindo) return;
    setState(() {});
    _verificarConclusao();
  }

  void _verificarConclusao() {
    final url = _envio?.urlConfirmada;
    if (url == null || _saindo || _rotaAtual == false) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ciclo = WidgetsBinding.instance.lifecycleState;
      if (!mounted ||
          _saindo ||
          ModalRoute.of(context)?.isCurrent == false ||
          (ciclo != null && ciclo != AppLifecycleState.resumed)) {
        return;
      }
      _saindo = true;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => Tela4(
            selectedFrame: widget.selectedFrame,
            imagePath: widget.imagePath,
            displayUrl: url,
          ),
        ),
      );
    });
  }

  void _proximaPessoa() {
    if (_envio == null || _saindo) return;
    _saindo = true;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const Tela1()),
      (_) => false,
    );
  }

  void _voltarParaRevisao() {
    if (_saindo) return;
    _saindo = true;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => Tela3(
          selectedFrame: widget.selectedFrame,
          imagePath: widget.imagePath,
          destino: widget.destino,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _limiteDaTela?.cancel();
    _fila.removeListener(_mudouEnvio);
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_video?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final envio = _envio;
    final podeSeguir = envio != null && (_demorou || envio.precisaRevisao);
    final verAviso = podeSeguir && (!_avisoFechado || envio.precisaRevisao);
    final tamanho = MediaQuery.sizeOf(context);
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            if (_videoPronto)
              FittedBox(
                fit: BoxFit.cover,
                child: SizedBox(
                  width: _video!.value.size.width,
                  height: _video!.value.size.height,
                  child: VideoPlayer(_video!),
                ),
              )
            else
              const Center(
                child: CircularProgressIndicator(color: Colors.white),
              ),
            Positioned(
              bottom: tamanho.height * 0.03,
              left: 16,
              right: 16,
              child: Center(
                child: Text(
                  envio == null
                      ? 'Processando...'
                      : 'Aguardando confirmação do envio...',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: tamanho.width * 0.026,
                  ),
                ),
              ),
            ),
            if (podeSeguir && !verAviso)
              Positioned(
                right: 24,
                bottom: 24,
                child: FilledButton(
                  onPressed: _proximaPessoa,
                  child: const Text('Atender próxima pessoa'),
                ),
              ),
            if (_falhaLocal || verAviso)
              ColoredBox(
                color: Colors.black54,
                child: AlertDialog(
                  scrollable: true,
                  title: Text(
                    _falhaLocal
                        ? 'Não foi possível guardar a foto'
                        : envio!.precisaRevisao
                        ? 'Envio pendente'
                        : 'O envio da foto está demorando',
                  ),
                  content: Text(
                    _falhaLocal
                        ? 'Volte para a revisão e tente salvar esta foto novamente.'
                        : envio!.precisaRevisao
                        ? 'Sua foto está guardada no robô. Consulte os envios pendentes no admin para verificar o que aconteceu.'
                        : 'Sua foto está guardada no robô. Você pode aguardar o QR Code ou seguir para o próximo atendimento.',
                  ),
                  actions: [
                    if (_falhaLocal)
                      FilledButton(
                        onPressed: _voltarParaRevisao,
                        child: const Text('Voltar para a revisão'),
                      )
                    else ...[
                      if (!envio!.precisaRevisao)
                        TextButton(
                          onPressed: () => setState(() => _avisoFechado = true),
                          child: const Text('Aguardar QR Code'),
                        ),
                      FilledButton(
                        onPressed: _proximaPessoa,
                        child: const Text('Atender próxima pessoa'),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// Mesma composição do fluxo de fotos: mínimo Full HD, com proporção preservada.
Uint8List _comporFoto((Uint8List, Uint8List) imagens) {
  final (foto, moldura) = imagens;
  final base = img.decodeImage(foto);
  final quadro = img.decodeImage(moldura);
  if (base == null || quadro == null) {
    throw const FormatException('Imagem ou moldura inválida.');
  }

  final escala = max(1.0, max(1920 / base.width, 1080 / base.height));
  final largura = (base.width * escala).round();
  final altura = (base.height * escala).round();
  final ampliada = img.copyResize(
    base,
    width: largura,
    height: altura,
    interpolation: img.Interpolation.cubic,
  );
  final orientada = (base.width > base.height) == (quadro.width > quadro.height)
      ? quadro
      : img.copyRotate(quadro, angle: 90);
  final fatorQuadro = min(largura / orientada.width, altura / orientada.height);
  final camada = img.copyResize(
    orientada,
    width: (orientada.width * fatorQuadro).round(),
    height: (orientada.height * fatorQuadro).round(),
    interpolation: img.Interpolation.cubic,
  );
  final finalizada = img.Image(width: largura, height: altura);
  img.compositeImage(finalizada, ampliada, dstX: 0, dstY: 0);
  img.compositeImage(
    finalizada,
    camada,
    dstX: (largura - camada.width) ~/ 2,
    dstY: (altura - camada.height) ~/ 2,
  );
  return img.encodeJpg(finalizada, quality: 100);
}
