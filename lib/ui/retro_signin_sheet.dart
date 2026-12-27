import 'package:homedeck/core/retro_signin.dart';
import 'package:homedeck/ui/appearance_scope.dart';
import 'package:homedeck/ui/branding.dart';
import 'package:homedeck/ui/on_screen_keyboard.dart';
import 'package:material_ui/material_ui.dart';

/// M97 RetroAchievements sign-in, drawn over Settings. HomeScreen drives it
/// (D-pad moves on the keyboard, A presses a key, B cancels); it never
/// takes focus, so the Settings "Sign in" button keeps it and its Enter is
/// A here. The user name is painted but kept out of semantics (UIA Names
/// never carry it); the key is shown as dots.
class RetroSignInSheet extends StatelessWidget {
  const RetroSignInSheet({
    super.key,
    required this.session,
    required this.scale,
    required this.onPressKey,
  });

  final RetroSignInSession session;
  final double scale;

  /// A tapped key (row, column): press it like A.
  final void Function(int row, int col) onPressKey;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) => _build(context),
    );
  }

  Widget _field({
    required Key key,
    required String label,
    required String shown,
    required String semantics,
    required bool active,
    required Color text,
    required Color muted,
  }) {
    return Semantics(
      label: semantics,
      selected: active,
      excludeSemantics: true,
      child: Container(
        key: key,
        width: 520,
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: HomeDeckColors.glass,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: active ? HomeDeckColors.cyan : HomeDeckColors.glassEdge,
            width: active ? 3 : 1,
          ),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 120,
              child: Text(
                label,
                style: TextStyle(
                  color: muted,
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                ),
              ),
            ),
            Expanded(
              child: Text(
                shown.isEmpty ? ' ' : shown,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: text,
                  fontWeight: FontWeight.w700,
                  fontSize: 20,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _build(BuildContext context) {
    final look = AppearanceScope.of(context);
    final s = session;
    final size = MediaQuery.sizeOf(context);
    return ExcludeFocus(
      child: Material(
        color: Colors.black.withValues(alpha: 0.45),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: size.width * 0.94,
              maxHeight: size.height * 0.92,
            ),
            child: Material(
              key: const Key('retro-signin-sheet'),
              color: look.panel,
              elevation: 10,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
                side: const BorderSide(color: HomeDeckColors.cyan, width: 3),
              ),
              child: Padding(
                padding: const EdgeInsets.all(20),
                // Scales down as one block so every key and both fields stay
                // inside the sheet at 960x600 @150 % and large text.
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Sign in to RetroAchievements',
                        style: TextStyle(
                          color: look.panelText,
                          fontWeight: FontWeight.w800,
                          fontSize: 24,
                        ),
                      ),
                      const SizedBox(height: 6),
                      SizedBox(
                        width: 520,
                        child: Text(
                          'Your RetroAchievements user name and the Web API '
                          'key from your RetroAchievements settings page '
                          '(not your password). Saved in Windows Credential '
                          'Manager for this Windows user. B cancels.',
                          style: TextStyle(
                            color: look.panelMuted,
                            fontSize: 14,
                            height: 1.3,
                          ),
                        ),
                      ),
                      _field(
                        key: const Key('retro-signin-user'),
                        label: 'User name',
                        shown: s.user,
                        semantics: 'User name, ${s.userLength} characters',
                        active: s.active == RetroSignInField.user,
                        text: look.panelText,
                        muted: look.panelMuted,
                      ),
                      _field(
                        key: const Key('retro-signin-key'),
                        label: 'Web API key',
                        shown: s.maskedKey,
                        semantics: 'Web API key, ${s.keyLength} characters',
                        active: s.active == RetroSignInField.key,
                        text: look.panelText,
                        muted: look.panelMuted,
                      ),
                      SizedBox(
                        width: 520,
                        height: 44,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            s.busy
                                ? 'Checking with RetroAchievements…'
                                : s.message ?? '',
                            key: const Key('retro-signin-message'),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: s.message != null && !s.busy
                                  ? HomeDeckColors.danger
                                  : look.panelMuted,
                              fontSize: 14,
                              height: 1.3,
                            ),
                          ),
                        ),
                      ),
                      OnScreenKeyboard(
                        keyPrefix: 'retro-signin',
                        row: s.row,
                        col: s.col,
                        scale: scale.clamp(0.8, 1.0),
                        rows: s.rows,
                        labelFor: s.labelFor,
                        isWide: RetroSignInSession.isWideKey,
                        onTap: onPressKey,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
