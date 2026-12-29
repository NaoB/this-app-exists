import '../apps/chan_explorer/chan_explorer.dart';
import '../apps/sound_meter/sound_meter.dart';
import '../apps/works_on_my_machine/works_on_my_machine.dart';
import 'mini_app.dart';

/// Every mini app shown on the home screen, in display order.
/// Adding a mini app = one import + one entry here.
final List<MiniApp> miniApps = [
  worksOnMyMachineApp,
  soundMeterApp,
  chanExplorerApp,
];
