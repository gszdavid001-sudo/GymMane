import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/l10n.dart';
import '../services/apple_watch.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import 'glass.dart';
import 'ui_kit.dart';

const _kGuideUrl = 'https://github.com/gszdavid001-sudo/GymMane/blob/main/APPLE_WATCH.md';

void showAppleWatchSheet(BuildContext context) {
  AppleWatch.instance.refresh();
  showAppSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _AppleWatchSheet(),
  );
}

class _AppleWatchSheet extends StatelessWidget {
  const _AppleWatchSheet();

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final watch = AppleWatch.instance;
    return Container(
      padding: sheetPad(context),
      decoration: sheetDecoration(gc),
      child: ListenableBuilder(
        listenable: watch,
        builder: (context, _) {
          final at = watch.sentAt;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SheetHandle(),
              const SizedBox(height: 16),
              SheetTitle(t.appleWatchRow, subtitle: t.appleWatchBody),
              const SizedBox(height: 18),
              Semantics(
                button: !watch.installed,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: watch.installed
                      ? null
                      : () => launchUrl(Uri.parse(_kGuideUrl), mode: LaunchMode.externalApplication),
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(color: gc.bgRaised2, borderRadius: BorderRadius.circular(20)),
                    child: Row(children: [
                      Icon(watch.installed ? PhosphorIconsRegular.watch : PhosphorIconsRegular.downloadSimple,
                          size: 22, color: gc.accent),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(watch.installed ? t.appleWatchReady : t.appleWatchMissing,
                            style: AppTheme.f(13.5, weight: FontWeight.w600, color: gc.text, height: 1.35)),
                      ),
                    ]),
                  ),
                ),
              ),
              if (watch.installed) ...[
                const SizedBox(height: 14),
                Text(at == null ? t.watchNever : t.watchLast('${t.shortDate(at)} · ${t.clockTime(at)}'),
                    textAlign: TextAlign.center,
                    style: AppTheme.f(12.5, weight: FontWeight.w600, color: gc.textSecondary, height: 1.4)),
                const SizedBox(height: 14),
                PrimaryButton(label: t.watchSyncNow, onTap: watch.busy ? null : watch.syncNow),
              ],
            ],
          );
        },
      ),
    );
  }
}
