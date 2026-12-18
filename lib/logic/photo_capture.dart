import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show PlatformException;
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;

import '../data/database.dart';

/// Qual tela abriu a câmera/galeria. Serve para saber para onde voltar
/// quando o Android destrói a Activity enquanto o app da câmera está aberto.
/// [quick] é o lançamento rápido de compra, aberto pelo botão flutuante.
enum PhotoFlow { find, form, quick }

/// Erro de foto com mensagem pronta para mostrar ao usuário.
class PhotoException implements Exception {
  final String message;
  const PhotoException(this.message);

  @override
  String toString() => message;
}

/// Foto (ou erro) recuperada depois que o Android matou o app durante a captura.
class LostPhoto {
  final String? path;
  final String? error;
  final PhotoFlow? flow;
  final int? productId;
  const LostPhoto({this.path, this.error, this.flow, this.productId});
}

/// Traduz o erro do image_picker em uma mensagem útil. Sempre inclui o código
/// original, para que um erro inesperado possa ser diagnosticado pela tela.
String describePickError(PlatformException e) {
  switch (e.code) {
    case 'camera_access_denied':
      return 'Sem permissão para usar a câmera. Libere em Configurações do Android '
          '> Apps > Me Lembra Aí > Permissões > Câmera.';
    case 'already_active':
      return 'A câmera ainda está aberta. Aguarde um instante e tente de novo.';
    default:
      final detail = (e.message == null || e.message!.isEmpty) ? '' : ' ${e.message}';
      return 'Não foi possível obter a foto (${e.code}).$detail';
  }
}

/// Camada única de captura de foto. Evita que a falha do image_picker passe em silêncio
/// e recupera a foto quando o Android destrói a Activity durante a captura.
class PhotoCapture {
  PhotoCapture._();

  static final ImagePicker _picker = ImagePicker();

  static File get _markerFile =>
      File(p.join(p.dirname(AppDb.instance.photosDir), 'photo_flow.json'));

  /// Anota qual tela abriu a câmera. Se o Android matar o app, é isso que permite
  /// reabrir a tela certa com a foto recuperada. Falha aqui nunca bloqueia a captura.
  static Future<void> _writeMarker(PhotoFlow flow, int? productId) async {
    try {
      await _markerFile.writeAsString(
        jsonEncode({'flow': flow.name, 'productId': productId}),
        flush: true,
      );
    } catch (_) {}
  }

  static Future<Map<String, Object?>?> _readMarker() async {
    try {
      final file = _markerFile;
      if (!await file.exists()) return null;
      final data = jsonDecode(await file.readAsString());
      return data is Map<String, Object?> ? data : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> _clearMarker() async {
    try {
      final file = _markerFile;
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  /// Abre a câmera ou a galeria. Devolve o caminho da imagem, ou null se o usuário cancelou.
  /// Lança [PhotoException] (com mensagem pronta) se algo der errado.
  static Future<String?> pick(
    ImageSource source, {
    required PhotoFlow flow,
    int? productId,
    double maxWidth = 1600,
  }) async {
    await _writeMarker(flow, productId);
    try {
      final file = await _picker.pickImage(
        source: source,
        imageQuality: 85,
        maxWidth: maxWidth,
      );
      await _clearMarker();
      if (file == null) return null;
      if (!await File(file.path).exists()) {
        throw const PhotoException('A foto foi tirada, mas o arquivo não foi encontrado. Tente novamente.');
      }
      return file.path;
    } on PlatformException catch (e) {
      await _clearMarker();
      throw PhotoException(describePickError(e));
    } on PhotoException {
      rethrow;
    } catch (e) {
      await _clearMarker();
      throw PhotoException('Não foi possível obter a foto: $e');
    }
  }

  /// Chamar uma vez na abertura do app (Android). Se o sistema destruiu a Activity enquanto
  /// a câmera estava aberta, devolve a foto (ou o erro) que ficou perdida; senão, null.
  static Future<LostPhoto?> recoverLost() async {
    if (!Platform.isAndroid) return null;
    try {
      final response = await _picker.retrieveLostData();
      if (response.isEmpty) return null;

      final marker = await _readMarker();
      await _clearMarker();

      final exception = response.exception;
      if (exception != null) {
        return LostPhoto(error: describePickError(exception));
      }
      final file = response.file;
      if (file == null || !await File(file.path).exists()) return null;

      final flowName = marker?['flow'];
      final id = marker?['productId'];
      return LostPhoto(
        path: file.path,
        flow: PhotoFlow.values.firstWhere(
          (f) => f.name == flowName,
          orElse: () => PhotoFlow.find,
        ),
        productId: id is int ? id : null,
      );
    } catch (_) {
      return null;
    }
  }
}
