import 'dart:async';

import 'package:camerashot/controle_cabeca.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const canal = MethodChannel('appfotos/robo');
  final controle = find.byType(Slider);
  Offset posicao(WidgetTester tester, int estagio) {
    final slider = tester.widget<Slider>(controle);
    final trilha = slider.padding!
        .resolve(TextDirection.ltr)
        .deflateRect(tester.getRect(controle));
    final x = trilha.left + trilha.width * (estagio - 1) / 3;
    return Offset(
      x.clamp(trilha.left + 1, trilha.right - 1).toDouble(),
      trilha.center.dy,
    );
  }

  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const app = MaterialApp(home: ControleCabeca(cor: Colors.blue));

  tearDown(() => messenger.setMockMethodCallHandler(canal, null));

  testWidgets('envia só o estágio em que o usuário solta o seletor', (
    tester,
  ) async {
    final chamadas = <MethodCall>[];
    final primeiroMovimento = Completer<int>();
    messenger.setMockMethodCallHandler(canal, (call) async {
      if (call.method == 'estagioCabeca') return 2;
      chamadas.add(call);
      if (chamadas.length == 1) return primeiroMovimento.future;
      return call.arguments['estagio'];
    });

    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
    expect(find.textContaining('Estágio'), findsNothing);
    expect(tester.widget<Slider>(controle).value, 2);
    expect(tester.widget<Slider>(controle).divisions, 3);

    final gesto = await tester.startGesture(posicao(tester, 2));
    await gesto.moveTo(posicao(tester, 3));
    await tester.pump();
    await gesto.moveTo(posicao(tester, 4));
    await tester.pump();
    expect(tester.widget<Slider>(controle).value, 4);
    expect(chamadas, isEmpty);

    await gesto.up();
    await tester.pump();

    expect(chamadas.single.method, 'moverCabeca');
    expect(chamadas.single.arguments, {'estagio': 4});
    expect(tester.widget<Slider>(controle).onChanged, isNull);
    expect(find.textContaining('Posição salva'), findsNothing);

    primeiroMovimento.complete(4);
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(controle).value, 4);
    expect(find.text('Posição salva.'), findsOneWidget);

    await tester.tapAt(posicao(tester, 4));
    await tester.pumpAndSettle();
    expect(chamadas, hasLength(1));

    for (var numero = 1; numero <= 3; numero++) {
      await tester.tapAt(posicao(tester, numero));
      await tester.pumpAndSettle();
      expect(chamadas.last.method, 'moverCabeca');
      expect(chamadas.last.arguments, {'estagio': numero});
      expect(tester.widget<Slider>(controle).value, numero);
    }
    expect(find.text('Posição salva.'), findsOneWidget);
    expect(find.textContaining('°'), findsNothing);

    final gestoCancelado = await tester.startGesture(posicao(tester, 3));
    await gestoCancelado.moveTo(posicao(tester, 1));
    await tester.pump();
    expect(tester.widget<Slider>(controle).value, 1);
    await gestoCancelado.cancel();
    await tester.pumpAndSettle();
    expect(chamadas, hasLength(4));
    expect(tester.widget<Slider>(controle).value, 3);
  });

  testWidgets('volta ao estágio salvo após uma falha de movimento', (
    tester,
  ) async {
    messenger.setMockMethodCallHandler(canal, (call) async {
      if (call.method == 'estagioCabeca') return 1;
      throw PlatformException(code: 'controle_indisponivel');
    });

    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
    await tester.tapAt(posicao(tester, 2));
    await tester.pumpAndSettle();

    expect(find.textContaining('Abra o app pelo menu do robô'), findsOneWidget);
    expect(find.textContaining('Posição salva'), findsNothing);
    expect(tester.widget<Slider>(controle).value, 1);
    expect(tester.widget<Slider>(controle).onChanged, isNotNull);
  });

  testWidgets(
    'ajusta na vertical e sinaliza quando a cabeça está em movimento',
    (tester) async {
      final chamadas = <MethodCall>[];
      final movendo = <bool>[];
      final confirmacao = Completer<int>();
      messenger.setMockMethodCallHandler(canal, (call) async {
        if (call.method == 'estagioCabeca') return 1;
        chamadas.add(call);
        return confirmacao.future;
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 48,
                height: 260,
                child: ControleCabeca(
                  cor: Colors.blue,
                  naCamera: true,
                  onMovendo: movendo.add,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final caixa = tester.getRect(find.byType(ControleCabeca));
      final x = caixa.center.dx;
      final gesto = await tester.startGesture(Offset(x, caixa.top + 17));
      await gesto.moveTo(Offset(x, caixa.bottom - 17));
      await tester.pump();
      expect(tester.widget<Slider>(controle).value, 4);
      expect(chamadas, isEmpty);

      await gesto.up();
      await tester.pump();
      expect(chamadas.single.arguments, {'estagio': 4});
      expect(movendo, [true]);
      expect(tester.widget<Slider>(controle).onChanged, isNull);

      confirmacao.complete(4);
      await tester.pumpAndSettle();
      expect(movendo, [true, false]);
      expect(tester.widget<Slider>(controle).value, 4);
      expect(find.textContaining('Estágio'), findsNothing);
    },
  );
}
