import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import 'app.dart';
import 'model/cards.dart';
import 'services/fx.dart';
import 'services/local_referee.dart';
import 'services/quest_display.dart';
import 'session/session.dart';
import 'session/session_controller.dart';
import 'session/store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (kIsWeb) {
    // Expose the accessibility tree to screen readers (and browser tests) from
    // the start instead of waiting for the hidden "enable accessibility" button.
    SemanticsBinding.instance.ensureSemantics();
  }
  final results = await Future.wait([
    ContentLibrary.load(rootBundle),
    PrefsSessionStore.open(),
  ]);
  final library = results[0] as ContentLibrary;
  final store = results[1] as PrefsSessionStore;
  final controller = SessionController(library: library, store: store)
    ..restore();
  final referee = createLocalRefereeService(controller);
  // A restored referee game serves its page again (on the same port when it
  // can, so an open referee page reconnects by itself). Where hosting isn't
  // possible, it continues as a one-phone game.
  final restored = controller.session;
  if (restored?.config.mode == PlayMode.referee) {
    if (!referee.supported || restored!.phase == Phase.gameResults) {
      controller.switchToClassic();
    } else {
      // On failure the in-game banner offers the QR screen or Classic Mode.
      unawaited(referee.startHost().catchError((Object _) {}));
    }
  }
  runApp(
    GameNightApp(
      controller: controller,
      fx: Fx(),
      store: store,
      referee: referee,
      questDisplay: createQuestDisplayService(controller),
    ),
  );
}
