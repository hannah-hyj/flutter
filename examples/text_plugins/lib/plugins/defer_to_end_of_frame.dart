// Copyright 2014 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import 'package:flutter/scheduler.dart';

/// Runs [callback] now if no frame is being produced, and otherwise at the
/// end of the current frame.
///
/// The lifecycle callbacks of a text plugin can run while widgets are being
/// built. A plugin that has listeners cannot notify them there, because a
/// listener that rebuilds a widget would do so during build. It notifies
/// through this function.
///
/// This is a helper of the plugins of this app. The framework has no such
/// API: it is a few lines that a plugin writes itself.
void deferToEndOfFrame(VoidCallback callback) {
  if (SchedulerBinding.instance.schedulerPhase ==
      SchedulerPhase.persistentCallbacks) {
    SchedulerBinding.instance.addPostFrameCallback(
      (Duration timeStamp) => callback(),
      debugLabel: 'deferToEndOfFrame',
    );
  } else {
    callback();
  }
}
