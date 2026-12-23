import "dart:async";

import "package:flutter/services.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/ui/tailtag_theme.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/widgets/status_banner.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";
import "package:tailtag_mobile/features/account_access/account_access_strings.dart";
import "package:tailtag_mobile/features/account_access/code_entry_screen.dart";
import "package:tailtag_mobile/features/account_access/email_address.dart";
import "package:tailtag_mobile/features/sign_in_methods/sign_in_methods_controller.dart";
import "package:tailtag_mobile/features/sign_in_methods/sign_in_methods_strings.dart";

/// Address entry, then code entry, for an email addition or change (#571).
///
/// The code stays in this screen's memory only. The sign-in methods screen
/// around it handles system Back.
class NewEmailScreen extends ConsumerStatefulWidget {
  /// Creates the screen.
  const new({super.key});

  @override
  ConsumerState<NewEmailScreen> createState() => _NewEmailScreenState();
}

class _NewEmailScreenState extends ConsumerState<NewEmailScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _code = TextEditingController();

  @override
  void initState() {
    super.initState();
    _code.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    super.dispose();
  }

  String? _validate(String? value) {
    final address = (value ?? "").trim();
    if (!isPlausibleEmailAddress(address)) {
      return AccountAccessStrings.emailInvalid;
    }
    final methods = ref.read(signInMethodsControllerProvider).methods;
    final mine = methods?.emails.any(
      (email) => email.address.toLowerCase() == address.toLowerCase(),
    );
    return mine ?? false ? SignInMethodsStrings.alreadyYours : null;
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(signInMethodsControllerProvider);
    final controller = ref.read(signInMethodsControllerProvider.notifier);
    final draft = state.draft;
    if (draft == null) {
      return const SizedBox.shrink();
    }
    final idle = state.change == null;
    final failure = state.failure;
    final failedChange = state.failedChange;
    final replacing = draft.replacing;
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(
          key: const Key("new-email-back"),
          onPressed: idle ? controller.backFromEmail : null,
        ),
        title: Text(
          draft.codeSent
              ? AccountAccessStrings.codeTitle
              : replacing == null
              ? SignInMethodsStrings.addEmailTitle
              : SignInMethodsStrings.changeEmailTitle,
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(TokenSpacing.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: TokenSpacing.lg,
            children: [
              Text(
                draft.codeSent
                    ? AccountAccessStrings.codeBody(draft.address)
                    : replacing == null
                    ? SignInMethodsStrings.addBody
                    : SignInMethodsStrings.changeBody(replacing.address),
                style: Theme.of(context).textTheme.bodyLarge,
              ),
              if (failure != null && failedChange != null)
                StatusBanner(
                  key: const Key("new-email-failure"),
                  tone: StatusTone.error,
                  message: SignInMethodsStrings.failureMessage(
                    failedChange,
                    failure,
                  ),
                )
              else if (state.codeResent)
                const StatusBanner(
                  key: Key("new-email-resent"),
                  tone: StatusTone.neutral,
                  message: AccountAccessStrings.codeResent,
                ),
              if (draft.codeSent)
                ..._codeEntry(context, state, controller)
              else
                ..._addressEntry(state, controller),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _addressEntry(
    SignInMethodsState state,
    SignInMethodsController controller,
  ) {
    final idle = state.change == null;
    void send() {
      if (_formKey.currentState?.validate() ?? false) {
        // A code belongs to one address.
        _code.clear();
        unawaited(controller.sendCode(_email.text));
      }
    }

    return [
      Form(
        key: _formKey,
        child: TextFormField(
          key: const Key("new-email-address"),
          controller: _email,
          enabled: idle,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.done,
          autocorrect: false,
          enableSuggestions: false,
          autofillHints: const [AutofillHints.email],
          decoration: const InputDecoration(
            labelText: AccountAccessStrings.emailLabel,
            helperText: SignInMethodsStrings.emailHelper,
            helperMaxLines: 3,
            errorMaxLines: 3,
          ),
          validator: _validate,
          onFieldSubmitted: (_) => send(),
        ),
      ),
      TailTagButton(
        key: const Key("new-email-send"),
        label: AccountAccessStrings.sendCode,
        loading: state.change == SignInMethodsChange.sendCode,
        onPressed: idle ? send : null,
      ),
    ];
  }

  List<Widget> _codeEntry(
    BuildContext context,
    SignInMethodsState state,
    SignInMethodsController controller,
  ) {
    final idle = state.change == null;
    final complete = _code.text.length == emailCodeLength;
    return [
      TextField(
        key: const Key("new-email-code"),
        controller: _code,
        enabled: idle,
        keyboardType: TextInputType.number,
        textInputAction: TextInputAction.done,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.headlineSmall
            ?.copyWith(letterSpacing: 6),
        autocorrect: false,
        enableSuggestions: false,
        autofillHints: const [AutofillHints.oneTimeCode],
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(emailCodeLength),
        ],
        decoration: const InputDecoration(
          labelText: AccountAccessStrings.codeLabel,
        ),
      ),
      TailTagButton(
        key: const Key("new-email-verify"),
        label: AccountAccessStrings.verify,
        loading: state.change == SignInMethodsChange.verifyCode,
        onPressed: idle && complete
            ? () => controller.verifyCode(_code.text)
            : null,
      ),
      TailTagButton(
        key: const Key("new-email-resend"),
        label: AccountAccessStrings.resend,
        variant: TailTagButtonVariant.secondaryText,
        loading: state.change == SignInMethodsChange.resendCode,
        onPressed: idle ? controller.resendCode : null,
      ),
      TailTagButton(
        key: const Key("new-email-other"),
        label: SignInMethodsStrings.otherAddress,
        variant: TailTagButtonVariant.secondaryText,
        onPressed: idle ? controller.backFromEmail : null,
      ),
    ];
  }
}
