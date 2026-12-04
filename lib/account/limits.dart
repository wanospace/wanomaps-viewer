/// Guest limit on PDF maps/documents and .wmp projects (KML, KMZ, GPX, GeoJSON and offline
/// basemaps are not limited). Nothing is ever deleted: files above the limit stay in the Library,
/// locked, and open again after signing in.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/i18n.dart';
import '../overlays/overlay_item.dart';
import '../overlays/overlay_store.dart';
import '../projects/project_library.dart';
import 'account.dart';
import 'account_screen.dart';

String projectKey(ProjectSummary s) => 'p:${s.uid}';
String overlayKey(OverlayItem o) => 'o:${o.id}';
bool isLimitedOverlay(OverlayItem o) => o.kind != OverlayKind.vector;

/// Keys of limited files a guest cannot open right now (empty for members).
final lockedFilesProvider = Provider<Set<String>>((ref) {
  if (!kMemberLimits || ref.watch(accountProvider).isMember) return const {};
  final projects = ref.watch(projectsProvider).value ?? const <ProjectSummary>[];
  final overlays = ref.watch(overlaysProvider).value ?? const <OverlayItem>[];
  final all = <String, DateTime?>{
    for (final s in projects) projectKey(s): s.importedAt,
    for (final o in overlays.where(isLimitedOverlay)) overlayKey(o): o.importedAt,
  };
  if (all.length <= kGuestFileLimit) return const {};
  final open = openableForGuest(all);
  return {for (final k in all.keys) if (!open.contains(k)) k};
});

/// Number of PDF + project files on the device.
int limitedFileCount(WidgetRef ref) =>
    (ref.read(projectsProvider).value?.length ?? 0) + (ref.read(overlaysProvider).value?.where(isLimitedOverlay).length ?? 0);

/// Before adding a PDF or project: guests with [kGuestFileLimit] files are asked to sign up.
Future<bool> mayAddLimitedFile(BuildContext context, WidgetRef ref) async {
  await ref.read(projectsProvider.future);
  await ref.read(overlaysProvider.future);
  if (canAddLimitedFile(ref.read(accountProvider), limitedFileCount(ref))) return true;
  if (!context.mounted) return false;
  return requireMember(context, ref,
      trf('Without an account you can keep {n} PDF maps and WMP projects. Sign up to add more, or remove one in the Library.', {'n': kGuestFileLimit}));
}

/// Tap on a locked file.
Future<bool> mayOpenFile(BuildContext context, WidgetRef ref, String key) async {
  if (!ref.read(lockedFilesProvider).contains(key)) return true;
  return requireMember(context, ref,
      trf('This file is kept but locked: without an account {n} PDF maps and WMP projects can be opened. Sign in to open all of them.', {'n': kGuestFileLimit}));
}
