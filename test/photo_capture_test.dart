import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:precocerto/logic/photo_capture.dart';

void main() {
  group('describePickError', () {
    test('permissão da câmera negada explica onde liberar', () {
      final msg = describePickError(PlatformException(code: 'camera_access_denied'));
      expect(msg, contains('permissão'));
      expect(msg, contains('Câmera'));
    });

    test('câmera já em uso pede para aguardar', () {
      final msg = describePickError(PlatformException(code: 'already_active'));
      expect(msg, contains('Aguarde'));
    });

    test('erro desconhecido mostra o código e a mensagem originais', () {
      final msg = describePickError(PlatformException(code: 'xyz', message: 'falhou ao gravar'));
      expect(msg, contains('xyz'));
      expect(msg, contains('falhou ao gravar'));
    });

    test('erro desconhecido sem mensagem não deixa espaço sobrando', () {
      final msg = describePickError(PlatformException(code: 'xyz'));
      expect(msg, 'Não foi possível obter a foto (xyz).');
    });
  });
}
