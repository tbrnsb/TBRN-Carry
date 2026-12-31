/// Whether the tutorial's practice session is running.
///
/// A static flag rather than a provider because the side effects it gates are
/// reached from code that has no build context: a save handler, a notification
/// call, a reminder scheduler. Those call sites ask this one question and do
/// nothing else during a tour.
///
/// [suppressed] counts the effects the flag actually stopped. Tests read it to
/// prove a gate ran rather than that an effect merely happened to be quiet.
///
/// Not `@visibleForTesting`: the gated production code increments it too.
class PracticeMode {
  PracticeMode._();

  static bool active = false;

  static int suppressed = 0;
}
