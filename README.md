# PreçoCerto — Flutter / Android

Aplicativo local-first para cadastro de produtos e fornecedores, registro de compras e acompanhamento histórico de preços.

## Funcionalidades incluídas
- Cadastro de produtos com foto (câmera/galeria), categoria, descrição e código de barras.
- Leitura de código de barras pela câmera.
- Cadastro de fornecedores e contatos.
- Registro de compra com preço unitário, quantidade, data, fornecedor e observações.
- Histórico por produto, comparação com a compra imediatamente anterior e identificação de aumento/redução percentual.
- Contagem de fornecedores que já venderam cada produto.
- Dashboard com indicadores, investimento acumulado e gráfico de média de preços por mês.
- Persistência offline com SQLite.
- Geração automática de `data.sql` após cada gravação/alteração. O arquivo contém um snapshot SQL reproduzível dos dados e mantém todas as compras históricas.
- Proteção contra exclusão de produtos/fornecedores com compras vinculadas.

## Persistência e arquivo data.sql
O SQLite (`precocerto.db`) é o banco operacional do aplicativo, apropriado para consultas e integridade referencial no Android. O `data.sql` é reescrito automaticamente após cada mutação e contém comandos `DELETE` + `INSERT` dentro de transação para reconstruir o conteúdo das tabelas. Ele fica no diretório privado de documentos do app. A remoção/edição de um cadastro não apaga registros históricos de compras; exclusões vinculadas são bloqueadas.

O arquivo é privado do app por padrão. Para backup externo, use o gerenciador de arquivos/ADB ou implemente a ação de compartilhamento/exportação em uma próxima iteração.

## Requisitos
- Flutter SDK estável (Dart 3.3+)
- Android Studio / Android SDK
- JDK 17

## Executar
```bash
flutter pub get
flutter run
```

## Gerar APK
```bash
flutter build apk --release
```
APK: `build/app/outputs/flutter-apk/app-release.apk`

## Observações
- O reconhecimento por foto ainda não usa inteligência artificial/OCR. A foto é armazenada no cadastro e o produto pode ser localizado pelo nome ou código de barras. Para identificação automática por imagem seria necessário integrar um serviço/modelo de visão computacional e definir se o processamento será local ou em nuvem.
- O gráfico atual apresenta a média dos preços unitários registrados por mês, considerando todos os produtos juntos. A análise sazonal mais confiável por produto e categoria pode ser adicionada com mais volume de compras.
- `data.sql` é um backup SQL gerado pelo app, não substitui o banco SQLite em tempo de execução.
