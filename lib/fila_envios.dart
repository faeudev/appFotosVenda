import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'app_config.dart';
import 'evento.dart';
import 'licenca.dart';

class EnvioFoto {
  EnvioFoto(this.id, this.destino, this._pasta);

  final String id;
  final DestinoFoto destino;
  final Directory _pasta;

  String? urlConfirmada;
  String? mensagem;
  bool enviando = false;
  bool precisaRevisao = false;
  DateTime? _repetirEm;

  File get _foto => File('${_pasta.path}/foto.jpg');
}

class FilaEnvios extends ChangeNotifier with WidgetsBindingObserver {
  FilaEnvios();

  static final instance = FilaEnvios();
  static const _intervalo = Duration(seconds: 20);
  static const _prazo = Duration(minutes: 2);
  static final _idValido = RegExp(r'^[a-f0-9]{32}$');

  final _pendentes = <EnvioFoto>[];
  List<EnvioFoto> get pendentes => List.unmodifiable(_pendentes);
  Future<Directory>? _abertura;
  Timer? _alarme;
  bool _ocupada = false;
  bool _encerrada = false;
  bool disponivel = true;

  Future<void> iniciar() async {
    WidgetsBinding.instance.addObserver(this);
    Licenca.instance.addListener(_agendar);
    try {
      await _abrir();
      _agendar();
    } catch (e) {
      disponivel = false;
      debugPrint('Fila de fotos indisponível: $e');
      notifyListeners();
    }
  }

  Future<Directory> _abrir() => _abertura ??= _carregar();

  Future<Directory> _carregar() async {
    try {
      final suporte = await getApplicationSupportDirectory();
      final raiz = await Directory(
        '${suporte.path}/envios_pendentes',
      ).create(recursive: true);
      await for (final entrada in raiz.list(followLinks: false)) {
        if (entrada is! Directory) continue;
        final nome = entrada.uri.pathSegments.where((p) => p.isNotEmpty).last;
        if (nome.startsWith('.confirmado-')) {
          await _limpar(entrada);
          continue;
        }
        final preparando = nome.startsWith('.gravando-');
        final id = preparando ? nome.substring('.gravando-'.length) : nome;
        if (!_idValido.hasMatch(id)) continue;
        try {
          final dados =
              jsonDecode(
                    await File('${entrada.path}/destino.json').readAsString(),
                  )
                  as Map<String, dynamic>;
          final destino = DestinoFoto.fromJson(dados);
          if (await File('${entrada.path}/foto.jpg').length() == 0) continue;
          final pasta = preparando
              ? await entrada.rename('${raiz.path}/$id')
              : entrada;
          _pendentes.add(EnvioFoto(id, destino, pasta));
        } catch (e) {
          debugPrint('Não foi possível ler o envio $id: $e');
        }
      }
      disponivel = true;
      if (!_encerrada) notifyListeners();
      return raiz;
    } catch (_) {
      _abertura = null;
      rethrow;
    }
  }

  Future<EnvioFoto> guardar(DestinoFoto destino, Uint8List jpeg) async {
    final pasta = await _abrir();
    final random = Random.secure();
    final id = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final temporaria = await Directory('${pasta.path}/.gravando-$id').create();
    try {
      await File('${temporaria.path}/foto.jpg').writeAsBytes(jpeg, flush: true);
      await File(
        '${temporaria.path}/destino.json',
      ).writeAsString(jsonEncode(destino.toJson()), flush: true);
      final finalizada = await temporaria.rename('${pasta.path}/$id');
      final envio = EnvioFoto(id, destino, finalizada);
      _pendentes.add(envio);
      notifyListeners();
      _agendar();
      return envio;
    } catch (_) {
      await _limpar(temporaria);
      rethrow;
    }
  }

  static Future<void> _limpar(Directory pasta) async {
    try {
      if (await pasta.exists()) await pasta.delete(recursive: true);
    } on FileSystemException catch (e) {
      debugPrint('Não foi possível limpar os arquivos do envio: $e');
    }
  }

  void tentarAgora() {
    for (final envio in _pendentes.where(
      (envio) => envio.destino.vinculoAtivo,
    )) {
      envio.precisaRevisao = false;
      envio._repetirEm = null;
      if (!envio.enviando) envio.mensagem = null;
    }
    notifyListeners();
    _agendar();
  }

  void _agendar() {
    if (_ocupada || _encerrada) return;
    _alarme?.cancel();
    final agora = DateTime.now();
    DateTime? proximo;
    for (final envio in _pendentes) {
      if (!envio.destino.vinculoAtivo || envio.precisaRevisao) continue;
      final repetir = envio._repetirEm;
      if (repetir == null || !repetir.isAfter(agora)) {
        unawaited(_enviar(envio));
        return;
      }
      if (proximo == null || repetir.isBefore(proximo)) proximo = repetir;
    }
    if (proximo != null) _alarme = Timer(proximo.difference(agora), _agendar);
  }

  Future<void> _enviar(EnvioFoto envio) async {
    _ocupada = true;
    envio.enviando = true;
    envio.mensagem = null;
    notifyListeners();
    final cliente = http.Client();
    try {
      final destino = envio.destino;
      final cabecalho = AppConfig.instance.cabecalhoLicenca;
      final resposta = await (() async {
        final pedido = http.MultipartRequest(
          'POST',
          Uri.parse('${destino.painel}uploadImage.php'),
        );
        pedido.headers.addAll(cabecalho);
        pedido.fields.addAll({
          'pasta': AppConfig.instance.pastaFotos,
          'upload_id': envio.id,
          'evento_id': destino.evento,
          'autorizacao_evento': destino.autorizacao,
        });
        pedido.files.add(
          await http.MultipartFile.fromPath('imagem', envio._foto.path),
        );
        return http.Response.fromStream(await cliente.send(pedido));
      })().timeout(_prazo);

      final dados = jsonDecode(resposta.body);
      if (dados is Map &&
          resposta.statusCode == 200 &&
          dados['ok'] == true &&
          dados['upload_id'] == envio.id) {
        final pagina = dados['pagina'];
        final arquivo = dados['filePath'];
        final caminho = pagina is String && AppConfig.ehPaginaDoPainel(pagina)
            ? pagina
            : arquivo;
        if (caminho is! String || caminho.isEmpty) {
          throw const FormatException('Envio sem endereço da foto.');
        }
        final antiga = envio._pasta;
        final confirmada = await antiga.rename(
          '${antiga.parent.path}/.confirmado-${envio.id}',
        );
        envio.urlConfirmada = AppConfig.instance.urlCompartilhar(
          caminho,
          painel: destino.painel,
        );
        _pendentes.remove(envio);
        unawaited(AppConfig.instance.registrarFoto(enviada: true));
        unawaited(_limpar(confirmada));
      } else if (dados is Map &&
          resposta.statusCode >= 400 &&
          resposta.statusCode < 500 &&
          ![408, 429].contains(resposta.statusCode) &&
          dados['licenca'] != false) {
        envio.precisaRevisao = true;
        final texto = dados['message'];
        envio.mensagem = texto is String ? texto : 'O painel recusou o envio.';
        unawaited(AppConfig.instance.registrarFoto(enviada: false));
      } else {
        envio.mensagem = 'Aguardando confirmação do painel.';
      }
    } catch (e) {
      envio.mensagem = 'Aguardando nova tentativa de envio.';
      debugPrint('Envio ${envio.id} pendente: $e');
    } finally {
      cliente.close();
      _ocupada = false;
      envio.enviando = false;
      envio._repetirEm = DateTime.now().add(_intervalo);
      if (!_encerrada) {
        notifyListeners();
        _agendar();
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _agendar();
  }

  @override
  void dispose() {
    _encerrada = true;
    _alarme?.cancel();
    Licenca.instance.removeListener(_agendar);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
