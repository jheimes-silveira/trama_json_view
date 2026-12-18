# trama_json_view

Um editor JSON moderno e rápido para Flutter.
**Visualização em árvore** e **visualização em texto**, busca, formatação e marcações precisas de erros de colchetes/chaves.
Funciona na **Web**, Android, iOS, macOS, Windows e Linux.

🇺🇸 [Read in English](README.md)

Criado e mantido por **Jheime Silveira** como complemento do [`trama_ui`](https://pub.dev/packages/trama_ui).

## Recursos

- 🌲 **Visualização em árvore** - recolha/expanda qualquer bloco, edite chaves e valores inline, adicione / exclua / duplique / reordene nós, altere o tipo de um nó, copie seu caminho ou valor. Virtualizada para documentos grandes.
- 📝 **Visualização em texto** - editor de texto JSON com numeração de linhas e desfazer/refazer. JSON inválido nunca lança exceção.
- 🔎 **Busca nas duas visualizações** - chaves e valores, correspondência anterior/próxima, contador de ocorrências.
- ⚠️ **Marcação precisa de erros** - colchetes/chaves não fechados, inesperados ou incompatíveis são reportados com linha/coluna e listados na barra de status. Clique em um erro para ir até ele.
- ✅ **Confiável na Web** - as posições dos erros vêm do próprio parser do pacote (não do `FormatException.offset`).
- 🎨 **UI moderna** - temas claro e escuro derivados do seu `ColorScheme` / `ThemeData`, totalmente personalizáveis.
- 🌍 **Localizável** - todos os textos ficam em `TrJsonViewLabels` (padrão pt-BR, preset em inglês incluído).
- 📦 **Dependências mínimas** - apenas [`material_ui`](https://pub.dev/packages/material_ui) além do Flutter SDK.

## Primeiros passos

```yaml
dependencies:
  trama_json_view: ^0.1.1
```

```dart
import 'package:trama_json_view/trama_json_view.dart';
```

## Uso

### Básico

O `TrJsonView` ocupa o espaço que recebe, então coloque-o dentro de um `SizedBox`, `Expanded` ou um dialog com altura limitada.

```dart
SizedBox(
  height: 480,
  child: TrJsonView(
    json: '{"name": "Jheime", "tags": ["flutter", "dart"]}',
    onChanged: (value) => debugPrint('JSON válido: $value'),
  ),
)
```

`json` aceita tanto um **texto** JSON (`String`) quanto um valor já decodificado (`Map`, `List`, ...). `onChanged` recebe o valor decodificado e só é chamado quando o documento está **válido**.

### Usando um controller

Crie um `TrJsonViewController` quando quiser controlar o editor por fora:

```dart
class _MyState extends State<MyWidget> {
  late final controller = TrJsonViewController(json: initialJson);

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          children: [
            TextButton(onPressed: controller.format, child: const Text('Formatar')),
            TextButton(onPressed: controller.minify, child: const Text('Minificar')),
            TextButton(
              onPressed: () => controller.setMode(TrJsonViewMode.text),
              child: const Text('Texto'),
            ),
            TextButton(
              onPressed: controller.isValid ? () => save(controller.value) : null,
              child: const Text('Salvar'),
            ),
          ],
        ),
        Expanded(child: TrJsonView(controller: controller)),
      ],
    );
  }
}
```

| Membro | Descrição |
| --- | --- |
| `value` | Último valor decodificado válido (`Map`, `List`, ...). |
| `text` | Texto atual exatamente como digitado. |
| `isValid` / `isEmpty` / `diagnostics` | Validade e a lista de `TrJsonDiagnostic` (mensagem, linha, coluna). |
| `setText(String)` / `setJson(Object?)` | Substitui todo o documento, por exemplo após carregar de um servidor. |
| `format()` / `minify()` / `sortKeys()` | Transforma um documento válido. |
| `setMode(TrJsonViewMode)` / `toggleMode()` | Alterna entre árvore e texto. |
| `expandAll()` / `collapseAll()` | Expande/recolhe a árvore. |
| `openSearch()` / `setQuery(String)` / `nextMatch()` | Controla a busca por código. |
| `undo()` / `redo()` | Histórico. |
| `updateValue` / `renameKey` / `addChild` / `removeAt` / `duplicate` / `moveUp` / `moveDown` / `changeType` | Edições programáticas na árvore, endereçadas por `TrJsonPath`. |
| `goToDiagnostic(int)` | Vai até um erro na visualização de texto. |

### Callbacks

```dart
TrJsonView(
  json: text,
  onChanged: (value) {},         // apenas documentos válidos, valor decodificado
  onTextChanged: (text) {},      // toda alteração, válida ou não
  onErrorsChanged: (errors) {},  // lista vazia = válido
)
```

Texto inválido nunca lança exceção: `onChanged` simplesmente não é chamado até o documento voltar a ser válido, e `onErrorsChanged` informa o que está errado.

### Opções

```dart
TrJsonView(
  json: text,
  mode: TrJsonViewMode.tree,      // visualização inicial
  readOnly: false,
  showToolbar: true,
  showStatusBar: true,
  showLineNumbers: true,
  indent: 2,
  initialExpandDepth: 1,
  theme: TrJsonViewTheme.light(), // ou derive do seu ColorScheme
  labels: const TrJsonViewLabels.ptBR(),
  toolbarActions: [IconButton(onPressed: save, icon: const Icon(Icons.check))],
)
```

## Tema

Por padrão, o editor segue o `Theme.of(context)` (claro ou escuro) e deriva do `ColorScheme`. Para controle total:

```dart
TrJsonView(
  json: text,
  theme: TrJsonViewTheme.fromColorScheme(
    Theme.of(context).colorScheme,
  ).copyWith(
    style: TrJsonViewStyle.fromColorScheme(Theme.of(context).colorScheme).copyWith(
      radius: BorderRadius.circular(16),
      fontFamily: 'JetBrains Mono',
      keyColor: Colors.lightBlueAccent,
    ),
  ),
)
```

Você também pode registrar `TrJsonViewTheme` como uma `ThemeExtension` no `ThemeData` do seu app.

## Localização

```dart
TrJsonView(labels: const TrJsonViewLabels.english())

// ou sobrescreva textos específicos
TrJsonView(labels: const TrJsonViewLabels.ptBR().copyWith(format: 'Formatar'))
```

## Limitações

- Além de **todos** os problemas de colchetes/chaves, apenas o **primeiro** erro de sintaxe é reportado por vez (corrija-o e o próximo aparecerá).
- Editar na árvore reformata o documento com o `indent` configurado (a ordem das chaves é preservada).
- Enquanto o texto estiver inválido, a árvore continua exibindo a última versão válida, somente leitura, com um aviso com link para o erro.
- No Flutter Web, inteiros acima de 2^53 perdem precisão (limitação do JavaScript) quando editados na **árvore**; a visualização de texto nunca reescreve seu texto.

## Licença

MIT - veja [LICENSE](LICENSE).

## Autor

**Jheime Silveira**
GitHub: [@jheimes-silveira](https://github.com/jheimes-silveira)

---

Este pacote é um complemento do [`trama_ui`](https://pub.dev/packages/trama_ui), uma biblioteca de Design System para Flutter.
