import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../models.dart';
import 'common.dart';

/// The whole photo, to compare with the pill in hand. [fallback] shows when
/// there is none.
class MedPhoto extends StatelessWidget {
  const MedPhoto(this.med, {super.key, this.fallback = const SizedBox()});
  final Medication? med;
  final Widget fallback;

  @override
  Widget build(BuildContext context) {
    final file = StoreScope.of(context).photos.file(med?.photo ?? '');
    if (file == null) return fallback;
    return Container(
      // Fixed, so nothing below it jumps when the photo appears.
      height: 260,
      margin: const EdgeInsets.only(bottom: 16),
      child: Center(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Image.file(
            file,
            semanticLabel: 'Photo of ${med!.title}',
            errorBuilder: (_, _, _) => fallback,
          ),
        ),
      ),
    );
  }
}

/// Offers the camera, the photo library and, with [hasPhoto], removal. Returns
/// null when nothing changes, and no bytes when the photo should go.
Future<({Uint8List? bytes})?> choosePhoto(
  BuildContext context, {
  required bool hasPhoto,
}) async {
  Widget row(BuildContext context, IconData icon, String text, String value) =>
      ListTile(
        leading: Icon(icon),
        title: Text(text),
        onTap: () => Navigator.pop(context, value),
      );
  final choice = await showSheet<String>(
    context,
    (context) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Section(
        children: [
          row(context, Icons.photo_camera_outlined, 'Take a photo', 'camera'),
          row(
            context,
            Icons.photo_library_outlined,
            'Choose from your photos',
            'gallery',
          ),
          if (hasPhoto)
            row(context, Icons.delete_outline, 'Remove photo', 'remove'),
        ],
      ),
    ),
  );
  if (choice == null) return null;
  if (choice == 'remove') return (bytes: null);
  final camera = choice == 'camera';
  try {
    final picked = await ImagePicker().pickImage(
      source: camera ? ImageSource.camera : ImageSource.gallery,
      maxWidth: 1000,
      maxHeight: 1000,
      imageQuality: 80,
      // Skips a permission prompt, and leaves out where the photo was taken.
      requestFullMetadata: false,
    );
    if (picked == null) return null;
    final bytes = await picked.readAsBytes();
    try {
      File(picked.path).deleteSync();
    } catch (_) {
      // Only the picker's temporary copy. iOS clears those as well.
    }
    return (bytes: bytes);
  } on PlatformException catch (e) {
    if (!context.mounted) return null;
    if (e.code.contains('access')) {
      await _explainAccess(context, camera ? 'camera' : 'photos');
    } else {
      showMessage(context, 'Could not get the photo. Please try again.');
    }
  } catch (_) {
    if (context.mounted) {
      showMessage(context, 'Could not get the photo. Please try again.');
    }
  }
  return null;
}

/// A dialog, not a passing message: there are steps to read.
Future<void> _explainAccess(BuildContext context, String what) =>
    showCupertinoDialog<void>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: Text('No access to your $what'),
        content: Text(
          'To allow it, open the Settings app on your iPhone, find Pill '
          'Reminder, and turn on ${what == 'camera' ? 'Camera' : 'Photos'}.',
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
