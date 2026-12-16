import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:camerashot/animacao.dart';
import 'package:camerashot/app_config.dart';
import 'package:camerashot/evento.dart';
import 'package:camerashot/fila_envios.dart';
import 'package:camerashot/licenca.dart';
import 'package:camerashot/tela1.dart';
import 'package:camerashot/tela4.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
// Interfaces dos plugins já resolvidos, usadas para substituir o Android nos testes.
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
// ignore: depend_on_referenced_packages
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'token_teste.dart';

class _DiretorioTeste extends PathProviderPlatform {
  _DiretorioTeste(this.pasta);
  final Directory pasta;

  @override
  Future<String?> getApplicationSupportPath() async => pasta.path;
}

class _VideoTeste extends VideoPlayerPlatform {
  @override
  Future<void> init() async {}
  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async => 1;
  @override
  Stream<VideoEvent> videoEventsFor(int id) => Stream.value(
    VideoEvent(
      eventType: VideoEventType.initialized,
      size: const Size(32, 18),
      duration: const Duration(seconds: 20),
    ),
  );
  @override
  Future<void> setLooping(int id, bool value) async {}
  @override
  Future<void> setVolume(int id, double value) async {}
  @override
  Future<void> setPlaybackSpeed(int id, double value) async {}
  @override
  Future<void> play(int id) async {}
  @override
  Future<void> pause(int id) async {}
  @override
  Future<void> dispose(int id) async {}
  @override
  Future<Duration> getPosition(int id) async => Duration.zero;
  @override
  Widget buildViewWithOptions(VideoViewOptions options) => const SizedBox();
}

http.Response _json(int status, Object body) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

String _campo(http.Request pedido, String chave) => RegExp(
  'name="$chave"\\r\\n\\r\\n([^\\r\\n]+)',
).firstMatch(latin1.decode(pedido.bodyBytes))!.group(1)!;

http.Response _confirmar(http.Request pedido) => _json(200, {
  'ok': true,
  'upload_id': _campo(pedido, 'upload_id'),
  'pagina': 'painel/qr.php?e=2026-12-07-teste&f=foto.jpg',
});

Future<http.Response> _responderPainel(http.Request pedido) async {
  if (pedido.url.path.endsWith('/api/ativar.php')) {
    return _json(200, {
      'ok': true,
      'token': tokenTeste,
      'situacao': 'ativa',
      'vence': '',
    });
  }
  return _json(200, {
    'ok': true,
    'evento': {'nome': 'Ensaio'},
  });
}

Future<DestinoFoto> _destino() async {
  AppConfig.instance.dispositivoId = dispositivoTeste;
  final erro = await Licenca.instance.ativar('FM-VSGY-4Z72');
  expect(erro, isNull);
  return DestinoFoto(
    painel: AppConfig.instance.servidor,
    licenca: Licenca.instance.codigo,
    evento: '2026-12-07-teste',
    nome: 'Ensaio',
    autorizacao: 'autorizacao-teste',
  );
}

Future<void> _aguardar(bool Function() condicao) async {
  for (var i = 0; i < 150 && !condicao(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  expect(condicao(), isTrue);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'a fila reabre a foto guardada e repete o ID depois de reiniciar',
    () async {
      final pasta = await Directory.systemTemp.createTemp('fila-teste-');
      final diretorioAnterior = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _DiretorioTeste(pasta);
      addTearDown(() async {
        PathProviderPlatform.instance = diretorioAnterior;
        await pasta.delete(recursive: true);
      });

      final ids = <String>[];
      final eventos = <String>[];
      var rede = false;
      await http.runWithClient(
        () async {
          final destino = await _destino();
          final fila = FilaEnvios();
          await fila.iniciar();
          final foto = _jpeg();
          final envio = await fila.guardar(destino, foto);
          await _aguardar(() => !envio.enviando && envio.mensagem != null);
          expect(fila.pendentes, [envio]);
          expect(
            File(
              '${pasta.path}/envios_pendentes/${envio.id}/foto.jpg',
            ).readAsBytesSync(),
            foto,
          );
          fila.dispose();

          rede = true;
          final reaberta = FilaEnvios();
          try {
            await reaberta.iniciar();
            await _aguardar(() => reaberta.pendentes.isEmpty);
            expect(ids, [envio.id, envio.id]);
            expect(eventos, [destino.evento, destino.evento]);
            await _aguardar(
              () => Directory(
                '${pasta.path}/envios_pendentes',
              ).listSync().isEmpty,
            );
          } finally {
            reaberta.dispose();
          }
        },
        () => MockClient((pedido) async {
          if (!pedido.url.path.endsWith('/uploadImage.php')) {
            return _responderPainel(pedido);
          }
          ids.add(_campo(pedido, 'upload_id'));
          eventos.add(_campo(pedido, 'evento_id'));
          if (!rede) throw http.ClientException('Sem conexão de teste');
          return _confirmar(pedido);
        }),
      );
    },
  );

  testWidgets(
    'aguardar conserva a sessão e seguir ignora a confirmação tardia',
    (tester) async {
      final pasta = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('fila-tela-teste-'),
      ))!;
      final diretorioAnterior = PathProviderPlatform.instance;
      final videoAnterior = VideoPlayerPlatform.instance;
      PathProviderPlatform.instance = _DiretorioTeste(pasta);
      VideoPlayerPlatform.instance = _VideoTeste();
      final foto = File('${pasta.path}/foto.jpg')
        ..writeAsBytesSync(_jpeg(fullHd: true));
      final moldura = File('${pasta.path}/moldura.png')
        ..writeAsBytesSync(
          img.encodePng(img.Image(width: 1920, height: 1080, numChannels: 4)),
        );
      final resposta = Completer<void>();
      var tentativas = 0;

      try {
        await http.runWithClient(
          () async {
            final destino = (await tester.runAsync(_destino))!;
            await tester.pumpWidget(
              MaterialApp(
                home: Animacao(
                  selectedFrame: moldura.path,
                  imagePath: foto.path,
                  destino: destino,
                ),
              ),
            );
            for (var i = 0; i < 120 && tentativas == 0; i++) {
              await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 75)),
              );
              await tester.pump(const Duration(milliseconds: 10));
            }
            expect(tentativas, 1);
            expect(FilaEnvios.instance.pendentes, hasLength(1));
            await tester.pump(const Duration(seconds: 31));
            expect(find.text('O envio da foto está demorando'), findsOneWidget);

            await tester.tap(find.text('Aguardar QR Code'));
            await tester.pump();
            expect(find.byType(Animacao), findsOneWidget);
            expect(find.text('O envio da foto está demorando'), findsNothing);
            expect(tentativas, 1);

            await tester.tap(find.text('Atender próxima pessoa'));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 400));
            expect(find.byType(Tela1), findsOneWidget);
            expect(FilaEnvios.instance.pendentes, hasLength(1));

            resposta.complete();
            for (
              var i = 0;
              i < 100 && FilaEnvios.instance.pendentes.isNotEmpty;
              i++
            ) {
              await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 50)),
              );
              await tester.pump(const Duration(milliseconds: 10));
            }
            expect(FilaEnvios.instance.pendentes, isEmpty);
            expect(find.byType(Tela1), findsOneWidget);
            expect(find.byType(Tela4), findsNothing);
            await tester.pumpWidget(const SizedBox());
            await tester.pump();
          },
          () => MockClient((pedido) async {
            if (!pedido.url.path.endsWith('/uploadImage.php')) {
              return _responderPainel(pedido);
            }
            tentativas++;
            await resposta.future;
            return _confirmar(pedido);
          }),
        );
      } finally {
        await tester.pumpWidget(const SizedBox());
        if (!resposta.isCompleted) resposta.complete();
        final envios = Directory('${pasta.path}/envios_pendentes');
        for (
          var i = 0;
          i < 40 && envios.existsSync() && envios.listSync().isNotEmpty;
          i++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump();
        }
        FilaEnvios.instance.dispose();
        await tester.runAsync(() => pasta.delete(recursive: true));
        PathProviderPlatform.instance = diretorioAnterior;
        VideoPlayerPlatform.instance = videoAnterior;
      }
    },
  );
}

Uint8List _jpeg({bool fullHd = false}) => img.encodeJpg(
  img.Image(width: fullHd ? 1920 : 32, height: fullHd ? 1080 : 18),
);
