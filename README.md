# Me Lembra Aí — Flutter / Android

Aplicativo local-first para lojistas acompanharem **quanto pagam** pelos produtos que revendem.
Cadastre produto e fornecedor, registre cada compra e, na reposição, o app mostra o histórico:
se o produto subiu ou caiu de preço, se mudou de fornecedor e em que época do ano você costuma pagar menos.

## Funcionalidades

- **Buscar produto (tela inicial):** leia o código de barras ou fotografe o item e abra o histórico dele.
- **Produtos:** foto (câmera/galeria), categoria, observações e código de barras. Editar e excluir.
- **Fornecedores:** contato, telefone, e-mail. Editar e excluir (bloqueado se houver compras vinculadas).
- **Compras:** preço unitário, quantidade, data e observações. Ao escolher o produto, o app mostra a
  última compra e já compara o preço digitado com ela. Editar e excluir qualquer compra.
- **Detalhe do produto:** alerta de aumento/redução frente à compra anterior, aviso de troca de fornecedor,
  menor/maior/média, tempo desde a última compra, gráfico de evolução, comparação entre fornecedores
  e histórico completo com a variação de cada compra.
- **Painel:** alertas de preço, sazonalidade por mês do ano, índice de preços ao longo do tempo,
  gasto por mês, ranking de fornecedores e últimas compras.
- **data.sql:** gerado e sobrescrito automaticamente a cada alteração (ver abaixo).

## Como funciona o `data.sql`

O SQLite (`precocerto.db`) é o banco operacional. Após **cada** alteração o app reescreve o `data.sql`
inteiro, na pasta privada de documentos do app. O arquivo contém:

1. o schema (`CREATE TABLE IF NOT EXISTS ...`);
2. `DELETE` dos filhos para os pais e `INSERT` dos pais para os filhos (respeita as chaves estrangeiras);
3. tudo dentro de `BEGIN TRANSACTION` / `COMMIT`, uma instrução por linha.

A escrita é atômica (arquivo temporário + rename). Ao abrir o app com o banco **vazio** e um `data.sql`
válido presente, os dados são restaurados a partir dele. Em *Painel → ícone de dados* é possível ver o
estado do arquivo e exportá-lo (compartilhar) para fora do app.

As **fotos** ficam na pasta `photos/` do app; o `data.sql` guarda só o nome de cada arquivo.
Para não perdê-las ao trocar de celular, mantenha o backup automático do Android ativado.

## Busca por foto: como funciona e quais os limites

Não há IA em nuvem nem modelo embarcado. Cada foto cadastrada gera uma "assinatura" simples
(cores médias em grade, cores predominantes e formato geral de luminância) e a foto nova é comparada
com todas. O app **sugere até 5 candidatos** e você confirma com um toque.

- Funciona melhor com o produto sozinho, de frente e com fundo neutro, nas duas fotos.
- Itens muito parecidos entre si (mesma cor/formato) podem aparecer juntos: por isso a confirmação manual.
- O código de barras continua sendo o caminho mais preciso.
- Os rótulos "Muito parecido / Parecido / Pouco parecido" usam limites empíricos
  (`ProductMatch.label` em `lib/logic/image_signature.dart`) e podem ser ajustados com fotos reais.

## Sazonalidade e índices

Para comparar produtos de preços muito diferentes, cada compra vira uma razão
`preço pago / preço médio do próprio produto` (só entram produtos comprados 2 vezes ou mais).
O gráfico "Quando você paga menos" é a média dessa razão por mês do ano, e o "índice de preços"
(100 = média) é a mesma razão mês a mês. Quanto mais histórico (o ideal é 12 meses), mais confiável.

## Requisitos

- Flutter 3.50.3 (stable), Dart 3.8+
- JDK 17, Android SDK

## Executar

```bash
flutter pub get
flutter test
flutter run
```

## Gerar APK

```bash
flutter build apk --release
```

APK: `build/app/outputs/flutter-apk/app-release.apk`

Sem keystore configurado, o release é assinado com a chave de **debug** (serve para instalar e testar).
Para assinar com a sua chave, crie `android/key.properties` (já está no `.gitignore`):

```properties
storeFile=app/upload-keystore.jks
storePassword=...
keyAlias=...
keyPassword=...
```

## Gerar para iPhone (iOS)

O app tem todas as funcionalidades nas duas plataformas (câmera, código de barras, descontos,
avisos de preço no celular, backup com exportar/importar).

O workflow `Build iOS IPA` (GitHub Actions, em um Mac) gera a pasta `ios/`, compila e publica o
artefato **`ios-unsigned-ipa`** (`MeLembraAi-ios-unsigned.ipa`). Esse arquivo **não é assinado**:
a Apple só deixa instalar no iPhone depois de assinar. Opções:

- **Sem pagar:** instale com [AltStore](https://altstore.io) ou [Sideloadly](https://sideloadly.io)
  usando seu Apple ID (o app expira em 7 dias e precisa ser reinstalado).
- **Conta Apple Developer (US$ 99/ano):** assine e envie ao TestFlight/App Store pelo Xcode.

Localmente (precisa de um Mac com Xcode): `flutter create --platforms=ios .` e `flutter build ios`.

## CI (GitHub Actions)

O workflow `Build Android APK` roda `flutter analyze`, `flutter test` e `flutter build apk --release`, e
publica o APK como artefato. Para o CI assinar com a sua chave, crie os secrets
`ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` e `ANDROID_KEY_PASSWORD`.

## Estrutura

```
lib/
  core/      tema e formatação (parseDecimal, moeda, datas)
  data/      models e AppDb (SQLite + data.sql + fotos)
  logic/     analytics puro e assinatura de imagem (testáveis sem Flutter)
  ui/        telas e widgets
test/        testes unitários
```
