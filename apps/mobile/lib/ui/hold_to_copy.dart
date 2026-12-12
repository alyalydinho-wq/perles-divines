import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import 'site.dart';

/// Durée d’appui immobile à partir de laquelle lever le doigt ouvre le menu
/// de copie. Une petite vibration la signale.
const Duration kCopyHoldMin = Duration(milliseconds: 800);

/// Au-delà de cette durée, lever le doigt n’ouvre rien : le lecteur a gardé
/// le doigt posé pour lire, il ne voulait pas copier.
const Duration kCopyHoldMax = Duration(seconds: 3);

/// Un passage que l’appui long peut copier seul : un verset, un paragraphe.
class CopyUnit {
  const CopyUnit({required this.text, required this.label});

  /// Texte copié.
  final String text;

  /// Fin du bouton « Copier … » : « ce verset », « ce paragraphe ».
  final String label;
}

/// Marque [child] comme un passage copiable seul par [HoldToCopy].
///
/// Ne coûte qu’un objet de rendu léger : il peut entourer chaque mot d’une
/// longue sourate.
Widget copyUnit({
  required String text,
  required String label,
  required Widget child,
}) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return child;
  return MetaData(
    metaData: CopyUnit(text: trimmed, label: label),
    behavior: HitTestBehavior.translucent,
    child: child,
  );
}

/// Appui long et immobile pour copier, sans sélection de texte.
///
/// Le doigt posé n’entre pas en concurrence avec le défilement : les
/// événements sont seulement observés. Le menu s’ouvre quand le doigt se
/// lève, s’il est resté immobile entre [kCopyHoldMin] et [kCopyHoldMax].
/// Un doigt qui bouge, un second doigt ou un appui plus long n’ouvrent rien.
///
/// Le menu propose le passage touché (voir [copyUnit]) et tout le texte.
class HoldToCopy extends StatefulWidget {
  const HoldToCopy({super.key, required this.allText, required this.child});

  /// Texte copié par « Copier tout le texte ».
  final String allText;
  final Widget child;

  @override
  State<HoldToCopy> createState() => _HoldToCopyState();
}

class _HoldToCopyState extends State<HoldToCopy> {
  int? _pointer;
  Offset _start = Offset.zero;
  Duration _downAt = Duration.zero;
  // Des minuteries plutôt qu’un chronomètre : elles suivent l’horloge des
  // tests comme celle du téléphone. L’heure des événements du système sert
  // de secours quand l’appli, occupée, traite le doigt levé avant elles.
  Timer? _ready;
  Timer? _tooLong;
  bool _armed = false;
  bool _expired = false;
  CopyUnit? _unit;
  bool _menuOpen = false;

  @override
  void dispose() {
    _ready?.cancel();
    _tooLong?.cancel();
    super.dispose();
  }

  void _reset() {
    _ready?.cancel();
    _tooLong?.cancel();
    _ready = null;
    _tooLong = null;
    _armed = false;
    _expired = false;
    _pointer = null;
    _unit = null;
  }

  void _down(PointerDownEvent event) {
    if (_pointer != null) {
      // Second doigt : zoom ou geste à deux doigts, pas une copie.
      _reset();
      return;
    }
    if (_menuOpen || event.kind == PointerDeviceKind.mouse) return;
    _pointer = event.pointer;
    _start = event.position;
    _downAt = event.timeStamp;
    _unit = _unitAt(event.position);
    _ready = Timer(kCopyHoldMin, () {
      if (_pointer == null) return;
      _armed = true;
      unawaited(HapticFeedback.selectionClick());
    });
    _tooLong = Timer(kCopyHoldMax, () => _expired = true);
  }

  void _move(PointerMoveEvent event) {
    if (event.pointer != _pointer) return;
    if ((event.position - _start).distance > kTouchSlop) _reset();
  }

  void _up(PointerUpEvent event) {
    if (event.pointer != _pointer) return;
    final held = event.timeStamp - _downAt;
    final ready =
        (_armed || held >= kCopyHoldMin) && !(_expired || held > kCopyHoldMax);
    final unit = _unit;
    _reset();
    if (!ready) return;
    unawaited(_openMenu(unit));
  }

  void _cancel(PointerCancelEvent event) {
    if (event.pointer == _pointer) _reset();
  }

  /// Le passage le plus précis sous le doigt.
  CopyUnit? _unitAt(Offset position) {
    final result = HitTestResult();
    WidgetsBinding.instance.hitTestInView(
      result,
      position,
      View.of(context).viewId,
    );
    for (final entry in result.path) {
      final target = entry.target;
      if (target is RenderMetaData && target.metaData is CopyUnit) {
        return target.metaData as CopyUnit;
      }
    }
    return null;
  }

  Future<void> _openMenu(CopyUnit? unit) async {
    final all = widget.allText.trim();
    if (unit == null && all.isEmpty) return;
    _menuOpen = true;
    try {
      final chosen = await showModalBottomSheet<String>(
        context: context,
        backgroundColor: context.site.canvas,
        showDragHandle: true,
        builder: (context) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (unit != null)
                ListTile(
                  key: const Key('copy-unit'),
                  leading: const Icon(Icons.content_copy),
                  title: Text('Copier ${unit.label}'),
                  onTap: () => Navigator.pop(context, unit.text),
                ),
              if (all.isNotEmpty)
                ListTile(
                  key: const Key('copy-all'),
                  leading: const Icon(Icons.copy_all),
                  title: const Text('Copier tout le texte'),
                  onTap: () => Navigator.pop(context, all),
                ),
            ],
          ),
        ),
      );
      if (chosen == null || !mounted) return;
      await Clipboard.setData(ClipboardData(text: chosen));
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Copié'),
            duration: Duration(seconds: 2),
          ),
        );
    } finally {
      _menuOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: _down,
    onPointerMove: _move,
    onPointerUp: _up,
    onPointerCancel: _cancel,
    child: widget.child,
  );
}
