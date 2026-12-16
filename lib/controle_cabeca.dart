import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class ControleCabeca extends StatefulWidget {
  const ControleCabeca({
    super.key,
    required this.cor,
    this.naCamera = false,
    this.onMovendo,
  });

  final Color cor;
  final bool naCamera;
  final ValueChanged<bool>? onMovendo;

  @override
  State<ControleCabeca> createState() => _ControleCabecaState();
}

class _ControleCabecaState extends State<ControleCabeca> {
  static const _canal = MethodChannel('appfotos/robo');

  int? _estagio;
  int? _estagioEmAjuste;
  bool _carregando = true;
  bool _movendo = false;
  bool _erro = false;
  String _status = '';

  @override
  void initState() {
    super.initState();
    _carregarEstagio();
  }

  Future<void> _carregarEstagio() async {
    int? estagio;
    String? erro;
    try {
      estagio = await _canal.invokeMethod<int>('estagioCabeca');
    } on PlatformException {
      erro = 'Não foi possível consultar o estágio salvo.';
    } on MissingPluginException {
      erro = 'O controle da cabeça está indisponível neste aparelho.';
    }

    if (!mounted) return;
    setState(() {
      _estagio = estagio;
      _carregando = false;
      _erro = erro != null;
      _status = erro ?? '';
    });
  }

  Future<void> _mover(int estagio) async {
    if (_carregando || _movendo) return;
    if (estagio == _estagio) {
      setState(() => _estagioEmAjuste = null);
      return;
    }
    final onMovendo = widget.onMovendo;
    setState(() {
      _estagioEmAjuste = estagio;
      _movendo = true;
      _erro = false;
      _status = 'Ajustando a cabeça…';
    });
    onMovendo?.call(true);

    String mensagem;
    var erro = false;
    int? estagioSalvo;
    try {
      estagioSalvo = await _canal.invokeMethod<int>('moverCabeca', {
        'estagio': estagio,
      });
      if (estagioSalvo == null)
        throw PlatformException(code: 'falha_no_movimento');
      mensagem = 'Posição salva.';
    } on PlatformException catch (e) {
      erro = true;
      mensagem = switch (e.code) {
        'controle_indisponivel' =>
          'O controle está indisponível. Abra o app pelo menu do robô e tente novamente.',
        'movimento_em_andamento' =>
          'Aguarde o movimento atual e tente novamente.',
        'sem_resposta' => 'O robô demorou para responder. Tente novamente.',
        _ => 'Não foi possível ajustar a cabeça. Tente novamente.',
      };
    } on MissingPluginException {
      erro = true;
      mensagem = 'O controle da cabeça está indisponível neste aparelho.';
    }

    onMovendo?.call(false);
    if (!mounted) return;
    setState(() {
      if (!erro) _estagio = estagioSalvo;
      _estagioEmAjuste = null;
      _movendo = false;
      _erro = erro;
      _status = mensagem;
    });
    if (widget.naCamera && erro && ModalRoute.of(context)?.isCurrent != false) {
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(content: Text(mensagem)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final selecionado = _estagioEmAjuste ?? _estagio;
    final habilitado = !_carregando && !_movendo;
    final seletor = SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackHeight: 3,
        activeTrackColor: widget.cor.withValues(alpha: 0.65),
        inactiveTrackColor: widget.cor.withValues(alpha: 0.25),
        thumbColor: widget.cor,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 10),
        tickMarkShape: const RoundSliderTickMarkShape(tickMarkRadius: 3.5),
        activeTickMarkColor: widget.cor,
        inactiveTickMarkColor: widget.cor,
        disabledActiveTickMarkColor: widget.cor.withValues(alpha: 0.45),
        disabledInactiveTickMarkColor: widget.cor.withValues(alpha: 0.45),
      ),
      child: Listener(
        onPointerCancel: (_) => setState(() => _estagioEmAjuste = null),
        child: Slider(
          value: (selecionado ?? 1).toDouble(),
          min: 1,
          max: 4,
          divisions: 3,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          semanticFormatterCallback: (valor) => 'Estágio ${valor.round()}',
          onChanged: habilitado
              ? (valor) => setState(() => _estagioEmAjuste = valor.round())
              : null,
          onChangeEnd: habilitado
              ? (valor) {
                  if (_estagioEmAjuste != null) _mover(valor.round());
                }
              : null,
        ),
      ),
    );
    if (widget.naCamera) {
      return Material(
        color: Colors.white.withAlpha(200),
        borderRadius: BorderRadius.circular(16),
        elevation: 2,
        child: Semantics(
          label: 'Inclinação da cabeça',
          child: RotatedBox(quarterTurns: 1, child: seletor),
        ),
      );
    }

    return AlertDialog(
      scrollable: true,
      title: const Text('Ajustar cabeça'),
      content: SizedBox(
        width: 500,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(height: kMinInteractiveDimension, child: seletor),
            if (_movendo) ...[
              const SizedBox(height: 16),
              const LinearProgressIndicator(),
            ],
            if (_status.isNotEmpty) ...[
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                child: Text(
                  _status,
                  style: TextStyle(
                    color: _erro ? Theme.of(context).colorScheme.error : null,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Concluir', style: TextStyle(fontSize: 18)),
        ),
      ],
    );
  }
}
