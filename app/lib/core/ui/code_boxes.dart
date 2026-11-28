import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../strings.dart';
import '../theme/tokens.dart';

/// A row of digit boxes backed by one hidden text field, so paste and the
/// system one-time-code autofill work. Accepts only digits, strips pasted
/// spaces and ignores input beyond [length].
class CodeBoxes extends StatefulWidget {
  const CodeBoxes({
    super.key,
    this.length = 6,
    required this.onChanged,
    this.onCompleted,
    this.errorText,
  });

  final int length;
  final ValueChanged<String> onChanged;
  final ValueChanged<String>? onCompleted;

  /// Shown as text under the boxes; the boxes also take the error border, but
  /// colour is never the only signal.
  final String? errorText;

  static const double boxWidth = 46;
  static const double boxHeight = 54;
  static const double _gap = Tokens.s2;

  @override
  State<CodeBoxes> createState() => _CodeBoxesState();
}

class _CodeBoxesState extends State<CodeBoxes> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focus = FocusNode();
  String _last = '';

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _changed(String value) {
    final wasComplete = _last.length == widget.length;
    _last = value;
    widget.onChanged(value);
    if (value.length == widget.length && !wasComplete) {
      widget.onCompleted?.call(value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.tokens;
    final theme = Theme.of(context);
    final hasError = widget.errorText != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          label: Strings.codeFieldLabel(widget.length),
          textField: true,
          child: ExcludeSemantics(
            excluding: false,
            // No LayoutBuilder here: this widget must answer intrinsic size
            // queries (BrandHeaderScaffold's SliverFillRemaining asks).
            child: SizedBox(
              height: CodeBoxes.boxHeight,
              child: Stack(
                children: [
                  ExcludeSemantics(
                    child: ListenableBuilder(
                      listenable: Listenable.merge([_controller, _focus]),
                      builder: (context, _) {
                        final text = _controller.text;
                        final active = _focus.hasFocus
                            ? text.length.clamp(0, widget.length - 1)
                            : -1;
                        return Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            for (var i = 0; i < widget.length; i++) ...[
                              if (i > 0) const SizedBox(width: CodeBoxes._gap),
                              // Boxes are up to 46 wide and shrink on
                              // narrow screens rather than overflow.
                              Flexible(
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: CodeBoxes.boxWidth,
                                  ),
                                  child: Container(
                                    key: ValueKey('code-box-$i'),
                                    height: CodeBoxes.boxHeight,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: colors.card,
                                      borderRadius: BorderRadius.circular(
                                        Tokens.radius,
                                      ),
                                      border: Border.all(
                                        color: hasError
                                            ? colors.bad
                                            : i == active
                                            ? colors.accent
                                            : colors.line,
                                        width: i == active || hasError
                                            ? 2
                                            : 1.5,
                                      ),
                                    ),
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: _Digit(
                                        i < text.length ? text[i] : '',
                                        style: theme.textTheme.titleLarge,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        );
                      },
                    ),
                  ),
                  // The one real field: it covers the row, so a tap on
                  // any box focuses it. Its text and cursor are hidden.
                  Positioned.fill(
                    child: TextField(
                      controller: _controller,
                      focusNode: _focus,
                      autofillHints: const [AutofillHints.oneTimeCode],
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.done,
                      // Selection stays on so long-press offers Paste; the
                      // text, cursor and selection are all invisible.
                      enableInteractiveSelection: true,
                      showCursor: false,
                      cursorColor: const Color(0x00000000),
                      style: const TextStyle(
                        color: Color(0x00000000),
                        fontSize: 1,
                      ),
                      decoration: const InputDecoration(
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        counterText: '',
                        contentPadding: EdgeInsets.zero,
                      ),
                      inputFormatters: [
                        // Pasted spaces and anything that is not a digit
                        // go; then the length cap ignores the overflow.
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(widget.length),
                      ],
                      onChanged: _changed,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (hasError) ...[
          const SizedBox(height: Tokens.s2),
          Semantics(
            liveRegion: true,
            child: Text(
              widget.errorText!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.errorText,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// One digit, which pops into its box as it arrives.
class _Digit extends StatelessWidget {
  const _Digit(this.digit, {this.style});

  final String digit;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final text = Text(digit, key: ValueKey(digit), style: style);
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      return ScaleTransition(scale: kAlwaysCompleteAnimation, child: text);
    }
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 180),
      // A removed digit goes at once, so deleting never lags.
      reverseDuration: Duration.zero,
      switchInCurve: Curves.easeOutBack,
      transitionBuilder: (child, a) => ScaleTransition(scale: a, child: child),
      child: text,
    );
  }
}
