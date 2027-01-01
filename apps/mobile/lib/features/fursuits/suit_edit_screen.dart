import "dart:async";

import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/conventions/convention.dart";
import "package:tailtag_mobile/core/fursuits/fursuit.dart";
import "package:tailtag_mobile/core/fursuits/fursuit_providers.dart";
import "package:tailtag_mobile/core/fursuits/photo_crop_math.dart";
import "package:tailtag_mobile/core/fursuits/photo_picker.dart";
import "package:tailtag_mobile/core/ui/tailtag_theme.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/widgets/banner_scroll_top.dart";
import "package:tailtag_mobile/core/ui/widgets/status_banner.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";
import "package:tailtag_mobile/features/fursuits/fursuit_strings.dart";
import "package:tailtag_mobile/features/fursuits/suit_form.dart";
import "package:tailtag_mobile/features/fursuits/suit_widgets.dart";
import "package:tailtag_mobile/features/fursuits/suits_controller.dart";

/// The form that changes the photo, the name, and the bio of one suit (#640).
///
/// The API changes the text and the photo in two requests. The form sends the
/// changed text first and the photo second, and it stops at the first request
/// that does not land. The next save sends only what did not land.
class SuitEditScreen extends ConsumerStatefulWidget {
  /// Creates the form for suit [fursuitId].
  const new({
    required this.convention,
    required this.fursuitId,
    required this.onSaved,
    super.key,
  });

  /// The selected convention, or null when none is selected.
  final Convention? convention;

  /// The suit's server ID.
  final int fursuitId;

  /// Closes the form after every change is saved.
  final VoidCallback onSaved;

  @override
  ConsumerState<SuitEditScreen> createState() => _SuitEditScreenState();
}

class _SuitEditScreenState extends ConsumerState<SuitEditScreen> {
  @override
  void initState() {
    super.initState();
    // The suit screen below read the suit. Without it, the form reads the
    // suit itself. A provider cannot change while a widget builds.
    scheduleMicrotask(() {
      if (mounted && ref.read(_suits).fursuits == null) {
        unawaited(ref.read(_suits.notifier).read());
      }
    });
  }

  /// The suits at the convention that was active when the form opened. The
  /// photo, the name, and the bio do not depend on the convention. So another
  /// active convention, for example from another device, must not drop the
  /// changes of the owner or a save that runs.
  late final NotifierProvider<SuitsController, SuitsState> _suits =
      suitsControllerProvider(widget.convention?.id);

  /// Reads the suits of the screen below again after a change landed, also
  /// when another part of the save did not. It does so only if that screen
  /// shows another convention, because its suits are then older.
  void _onLanded() {
    final shown = suitsControllerProvider(widget.convention?.id);
    if (shown != _suits) {
      unawaited(ref.read(shown.notifier).read());
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(_suits);
    final fursuit = state.fursuit(widget.fursuitId);
    if (fursuit != null) {
      return _EditForm(
        suits: _suits,
        fursuit: fursuit,
        onLanded: _onLanded,
        onSaved: widget.onSaved,
      );
    }
    final banner = suitsBanner(state, ref.read(_suits.notifier).read);
    return Scaffold(
      appBar: AppBar(title: const Text(FursuitStrings.editSuit)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(TokenSpacing.xl),
          children: [
            ?banner,
            if (state.reading)
              const SuitsLoading()
            else if (state.fursuits != null)
              Text(
                FursuitStrings.suitMissing,
                key: const Key("edit-missing"),
                style: Theme.of(context).textTheme.bodyLarge,
              ),
          ],
        ),
      ),
    );
  }
}

/// How the last save of the form ended, when not every change landed.
enum _SaveProblem {
  /// The first request failed. [SuitsState.banner] says why.
  failed,

  /// The text had no definite answer.
  textUnknown,

  /// Only the photo was sent, and it had no definite answer.
  photoUnknown,

  /// The text is saved, and the photo is not.
  onlyPhotoFailed,

  /// The text is saved, and the photo had no definite answer.
  onlyPhotoUnknown;

  /// Whether a new read can show that the change did land.
  bool get isUnknown => switch (this) {
    textUnknown || photoUnknown || onlyPhotoUnknown => true,
    failed || onlyPhotoFailed => false,
  };
}

class _EditForm extends ConsumerStatefulWidget {
  const new({
    required this.suits,
    required this.fursuit,
    required this.onLanded,
    required this.onSaved,
  });

  final NotifierProvider<SuitsController, SuitsState> suits;

  /// The suit as the server last reported it. A part that differs from it is
  /// a change to send.
  final Fursuit fursuit;

  /// Called after the text, the photo, or both are saved.
  final VoidCallback onLanded;

  /// Closes the form after every change is saved.
  final VoidCallback onSaved;

  @override
  ConsumerState<_EditForm> createState() => _EditFormState();
}

class _EditFormState extends ConsumerState<_EditForm> {
  late final TextEditingController _name = TextEditingController(
    text: widget.fursuit.name,
  );
  late final TextEditingController _bio = TextEditingController(
    text: widget.fursuit.bio,
  );
  final GlobalKey _photoPart = GlobalKey();
  final GlobalKey _namePart = GlobalKey();
  final GlobalKey _bioPart = GlobalKey();

  /// The picked photo that is not saved yet, or null.
  PickedPhoto? _photo;

  /// The picker's or the server's message for the photo, or null.
  String? _photoMessage;
  String? _nameError;
  String? _bioError;

  _SaveProblem? _problem;
  bool _saving = false;

  /// Whether the photo choices, the picker, or the crop screen is open. The
  /// form can show while the picker still loads the photo.
  bool _picking = false;

  /// The server values that the fields follow. A field whose text equals its
  /// value here has no change of the owner. Null means that the field was sent
  /// and has no definite answer, so its text belongs to the owner.
  String? _followedName;
  String? _followedBio;

  /// The text of the last request, for a new read to confirm. A null part was
  /// not sent.
  ({String? name, String? bio})? _sentText;

  /// The last photo that the form sent, and the path of the saved photo
  /// before it. The server gives each upload a new path.
  ({PickedPhoto photo, String pathBefore})? _sentPhoto;

  @override
  void initState() {
    super.initState();
    _followedName = widget.fursuit.name;
    _followedBio = widget.fursuit.bio;
  }

  @override
  void didUpdateWidget(_EditForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A new read can bring a new name or bio. A field that the owner did not
    // change follows it. A changed field keeps the owner's text.
    final next = widget.fursuit;
    if (_followedName case final followed?) {
      if (_name.text == followed && next.name != followed) {
        _setSoon(_name, next.name);
      }
      _followedName = next.name;
    }
    if (_followedBio case final followed?) {
      if (_bio.text == followed && next.bio != followed) {
        _setSoon(_bio, next.bio);
      }
      _followedBio = next.bio;
    }
  }

  /// A text controller notifies its field, which cannot rebuild while this
  /// widget builds.
  void _setSoon(TextEditingController controller, String text) {
    final before = controller.text;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && controller.text == before) {
        controller.text = text;
      }
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _bio.dispose();
    super.dispose();
  }

  bool get _canSave =>
      !_saving &&
      !_picking &&
      // The controller allows one write at a time for each suit.
      !ref.read(widget.suits).writes.containsKey(widget.fursuit.id) &&
      _name.text.trim().isNotEmpty &&
      (_name.text != widget.fursuit.name ||
          _bio.text != widget.fursuit.bio ||
          _photo != null);

  Future<void> _pickPhoto() async {
    if (_picking) {
      return;
    }
    closeSuitKeyboard();
    setState(() => _picking = true);
    final PhotoPickOutcome outcome;
    try {
      outcome = await pickPhoto(
        context,
        ref.read(photoSourceProvider),
        cropper: ref.read(photoCropperProvider),
        shape: PhotoCropShape.roundedSquare,
      );
    } finally {
      if (mounted) {
        setState(() => _picking = false);
      }
    }
    if (!mounted) {
      return;
    }
    switch (outcome) {
      case PhotoPickCancelled():
        return;
      case PhotoPickProblem(:final message):
        setState(() => _photoMessage = message);
      case PhotoPicked(:final photo):
        setState(() {
          _photo = photo;
          _photoMessage = null;
        });
    }
  }

  Future<void> _save() async {
    if (!_canSave) {
      return;
    }
    closeSuitKeyboard();
    final controller = ref.read(widget.suits.notifier);
    final id = widget.fursuit.id;
    final name = _name.text == widget.fursuit.name ? null : _name.text;
    final bio = _bio.text == widget.fursuit.bio ? null : _bio.text;
    final photo = _photo;
    setState(() {
      _saving = true;
      _problem = null;
      _nameError = null;
      _bioError = null;
      _photoMessage = null;
    });
    final sendsText = name != null || bio != null;
    if (sendsText) {
      _sentText = (name: name, bio: bio);
      final result = await controller.updateText(id, name: name, bio: bio);
      if (!mounted) {
        return;
      }
      if (result is! SuitWriteDone) {
        _stop(result, textSaved: false, photoSent: false);
        return;
      }
      // The server can normalize the text. The fields show its values, so
      // the next save does not send them again.
      final saved = ref.read(widget.suits).fursuit(id);
      if (saved != null) {
        _name.text = saved.name;
        _bio.text = saved.bio;
        _followedName = saved.name;
        _followedBio = saved.bio;
      }
    }
    if (photo != null) {
      _sentPhoto = (photo: photo, pathBefore: widget.fursuit.photoUrl.path);
      final result = await controller.replacePhoto(id, photo);
      if (!mounted) {
        return;
      }
      if (result is! SuitWriteDone) {
        _stop(result, textSaved: sendsText, photoSent: true);
        return;
      }
    }
    setState(() {
      _saving = false;
      _photo = null;
    });
    _saySaved();
    widget
      ..onLanded()
      ..onSaved();
  }

  void _saySaved() => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(const SnackBar(content: Text(FursuitStrings.suitSaved)));

  /// Whether the owner changed the text after the last known server values.
  bool get _textChanged =>
      _name.text != _followedName || _bio.text != _followedBio;

  /// [name] as the server stores it. The server also applies Unicode NFC. The
  /// app does not, so a name that NFC changes never matches here. That only
  /// keeps the warning.
  static String _asStoredName(String name) =>
      name.trim().split(RegExp(r"\s+")).join(" ");

  /// [bio] as the server stores it, with the same limit as [_asStoredName].
  static String _asStoredBio(String bio) =>
      bio.trim().replaceAll(RegExp(r"\n{3,}"), "\n\n");

  /// Compares what the form sent with the suit that a new read gave, after a
  /// request with no definite answer. If the change did land, the warning
  /// ends, and later edits of the owner stay as changes to save. If not, the
  /// warning stays, because a slow request can still land.
  void _settle(SuitsState state) {
    final problem = _problem;
    final suit = state.fursuit(widget.fursuit.id);
    if (problem == null ||
        !problem.isUnknown ||
        suit == null ||
        state.reading ||
        state.readFailure != null) {
      return;
    }
    if (problem == _SaveProblem.textUnknown) {
      final sent = _sentText;
      final name = sent?.name;
      final bio = sent?.bio;
      if (sent == null ||
          (name != null && _asStoredName(name) != suit.name) ||
          (bio != null && _asStoredBio(bio) != suit.bio)) {
        return;
      }
      if (name != null) {
        _followedName = suit.name;
        if (_name.text == name) {
          _name.text = suit.name;
        }
      }
      if (bio != null) {
        _followedBio = suit.bio;
        if (_bio.text == bio) {
          _bio.text = suit.bio;
        }
      }
      setState(
        () => _problem = _photo == null || _textChanged
            ? null
            : _SaveProblem.onlyPhotoFailed,
      );
    } else {
      final sent = _sentPhoto;
      if (sent == null || suit.photoUrl.path == sent.pathBefore) {
        return;
      }
      setState(() {
        _problem = null;
        // A photo that the owner picked after that one stays.
        if (identical(_photo, sent.photo)) {
          _photo = null;
        }
      });
    }
    widget.onLanded();
    if (_problem == null && _photo == null && !_textChanged) {
      _saySaved();
    }
  }

  /// Ends a save that did not land with [result]. The form keeps the text and
  /// the photo of the owner, and it sends nothing again by itself.
  void _stop(
    SuitWriteResult result, {
    required bool textSaved,
    required bool photoSent,
  }) {
    final messages = result is SuitWriteFieldError
        ? result.messages
        : const <String, String>{};
    setState(() {
      _saving = false;
      _nameError = messages["name"];
      _bioError = messages["bio"];
      _photoMessage = messages["photo"];
      _problem = switch (result) {
        SuitWriteUnknown() when textSaved => _SaveProblem.onlyPhotoUnknown,
        SuitWriteUnknown() when photoSent => _SaveProblem.photoUnknown,
        SuitWriteUnknown() => _SaveProblem.textUnknown,
        _ when textSaved => _SaveProblem.onlyPhotoFailed,
        SuitWriteFieldError() => null,
        _ => _SaveProblem.failed,
      };
    });
    if (textSaved) {
      widget.onLanded();
    }
    if (_problem == _SaveProblem.textUnknown) {
      if (_sentText?.name != null) {
        _followedName = null;
      }
      if (_sentText?.bio != null) {
        _followedBio = null;
      }
    }
    // The read after an unknown answer can already be done.
    _settle(ref.read(widget.suits));
    // A banner scrolls the form to its top. Without one, the first refused
    // part scrolls into view.
    if (_problem == null) {
      showSuitFormPart(
        _nameError != null
            ? _namePart
            : _bioError != null
            ? _bioPart
            : _photoPart,
      );
    }
  }

  StatusBanner? _banner(SuitsState state) {
    final problem = _problem;
    final unknown = problem != null && problem.isUnknown;
    final text = switch (problem) {
      null => null,
      // The read after the unknown answer failed too.
      _ when unknown && !state.reading && state.readFailure != null => (
        StatusTone.warning,
        FursuitStrings.checkFailed,
      ),
      _SaveProblem.failed => suitWriteMessage(state),
      _SaveProblem.textUnknown || _SaveProblem.photoUnknown => (
        StatusTone.warning,
        FursuitStrings.writeUnknownOutcome,
      ),
      _SaveProblem.onlyPhotoFailed => (
        StatusTone.error,
        FursuitStrings.onlyPhotoNotSaved,
      ),
      _SaveProblem.onlyPhotoUnknown => (
        StatusTone.warning,
        FursuitStrings.onlyPhotoUnknown,
      ),
    };
    if (text == null) {
      return null;
    }
    return StatusBanner(
      key: const Key("edit-banner"),
      tone: text.$1,
      message: text.$2,
      // It only reads the suit. "Save changes" is the one way to send.
      actionLabel: unknown ? FursuitStrings.checkAgain : null,
      actionLoading: state.reading,
      onAction: unknown
          ? () => unawaited(ref.read(widget.suits.notifier).read())
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(widget.suits);
    ref.listen(widget.suits, (previous, next) {
      if ((previous?.reading ?? false) && !next.reading) {
        _settle(next);
      }
    });
    final banner = _banner(state);
    return PopScope(
      // Back does nothing while a save runs, and otherwise discards the
      // changes with no question (AC12).
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(title: const Text(FursuitStrings.editSuit)),
        body: SafeArea(
          child: BannerScrollTop(
            banner: banner,
            child: SingleChildScrollView(
              key: const Key("suit-edit-form"),
              primary: true,
              padding: const EdgeInsets.all(TokenSpacing.xl),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: TokenSpacing.lg,
                children: [
                  ?banner,
                  SuitPhotoField(
                    key: _photoPart,
                    fieldKey: "edit-photo",
                    picked: _photo,
                    name: widget.fursuit.name,
                    savedUrl: widget.fursuit.photoUrl,
                    message: _photoMessage,
                    onPick: _saving ? null : () => unawaited(_pickPhoto()),
                  ),
                  SuitNameField(
                    key: _namePart,
                    fieldKey: const Key("edit-name"),
                    controller: _name,
                    enabled: !_saving,
                    errorText: _nameError,
                    onChanged: () => setState(() => _nameError = null),
                    onDone: () => unawaited(_save()),
                  ),
                  SuitBioField(
                    key: _bioPart,
                    fieldKey: const Key("edit-bio"),
                    controller: _bio,
                    enabled: !_saving,
                    helperText: widget.fursuit.bio.isEmpty
                        ? null
                        : FursuitStrings.bioClearHint,
                    errorText: _bioError,
                    onChanged: () => setState(() => _bioError = null),
                  ),
                  ListenableBuilder(
                    listenable: Listenable.merge([_name, _bio]),
                    builder: (context, _) => TailTagButton(
                      key: const Key("edit-save"),
                      label: FursuitStrings.saveChanges,
                      loading: _saving,
                      onPressed: _canSave ? () => unawaited(_save()) : null,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
