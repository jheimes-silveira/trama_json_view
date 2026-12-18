import 'package:material_ui/material_ui.dart';

import 'package:trama_json_view/src/tr_json_view_controller.dart';
import 'package:trama_json_view/src/tr_json_view_labels.dart';
import 'package:trama_json_view/src/tr_json_view_style.dart';

/// Barra de status isolada com [RepaintBoundary] e escuta granular em
/// [TrJsonViewController.statusListenable].
final class TrJsonStatusBar extends StatelessWidget {
  const TrJsonStatusBar({
    super.key,
    required this.controller,
    required this.style,
    required this.labels,
  });

  final TrJsonViewController controller;
  final TrJsonViewStyle style;
  final TrJsonViewLabels labels;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: ListenableBuilder(
        listenable: controller.statusListenable,
        builder: (context, _) {
          final diagnostics = controller.diagnostics;
          final valid = controller.isValid;
          final processing = controller.isProcessing;
          final first = diagnostics.isEmpty ? null : diagnostics.first;
          final message = processing
              ? 'Processando…'
              : valid
                  ? '${labels.valid} • ${controller.nodeCount} nós'
                  : first == null
                      ? labels.invalid
                      : '${labels.invalid} — Linha ${first.line}, coluna ${first.column}: ${first.message}'
                          '${diagnostics.length > 1 ? ' (+${diagnostics.length - 1})' : ''}';

          return Container(
            decoration: BoxDecoration(
              color: style.toolbarColor,
              border: Border(
                top: BorderSide(
                  color: style.borderColor,
                  width: style.borderWidth,
                ),
              ),
            ),
            child: InkWell(
              onTap: diagnostics.isEmpty
                  ? null
                  : () => controller.goToDiagnostic(0),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                child: Row(
                  children: <Widget>[
                    if (processing)
                      SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: style.accentColor,
                        ),
                      )
                    else
                      Icon(
                        valid
                            ? Icons.check_circle_outline
                            : Icons.error_outline,
                        size: 16,
                        color: valid ? style.stringColor : style.errorColor,
                      ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        message,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: style.statusTextStyle.copyWith(
                          color: processing || valid
                              ? style.textColor
                              : style.errorColor,
                        ),
                      ),
                    ),
                    if (!processing && !valid && diagnostics.isNotEmpty)
                      Icon(
                        Icons.open_in_new,
                        size: 14,
                        color: style.mutedTextColor,
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
