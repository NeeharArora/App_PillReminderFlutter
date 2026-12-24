import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pill_reminder/app_data.dart';
import 'package:pill_reminder/models.dart';
import 'package:pill_reminder/ui/common.dart';

import 'support.dart';

class _Picker extends ImagePickerPlatform {
  Object? error;
  XFile? file = XFile.fromData(testPhoto);
  ImageSource? source;
  ImagePickerOptions? options;

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async {
    this.source = source;
    this.options = options;
    if (error case final e?) throw e;
    return file;
  }
}

AppData _withPhoto() =>
    AppData(meds: {'aspirin': testMed('Aspirin', photo: 'old.jpg')});

void main() {
  late _Picker picker;
  setUp(() => ImagePickerPlatform.instance = picker = _Picker());

  final row = find.byWidgetPredicate(
    (w) => w is MedIcon && w.photo != null && w.photo!.isNotEmpty,
  );
  Finder imageIn(Finder f) =>
      find.descendant(of: f, matching: find.byType(Image));

  appTest('a photo from the camera shows everywhere once saved', (app) async {
    await app.open(AppData(meds: {'aspirin': testMed('Aspirin')}));
    await app.tab('Medications');
    await app.tapText('Aspirin');
    await app.tapText('Edit');
    await app.tapText('Add a photo');
    expect(find.text('Remove photo'), findsNothing);
    await app.tapText('Take a photo');
    expect(picker.source, ImageSource.camera);
    expect(picker.options!.maxWidth, 1000);
    expect(picker.options!.requestFullMetadata, isFalse);
    expect(app.photoDir.listSync(), isEmpty);

    await app.tapText('Save');
    expect(app.photoDir.listSync(), hasLength(1));
    expect(find.bySemanticsLabel('Photo of Aspirin'), findsOneWidget);
    expect((await app.saved()).meds['aspirin']!.photo, isNotEmpty);
    await app.tap(find.byType(BackButton));
    expect(imageIn(row), findsOneWidget);
    await app.tab('Today');
    expect(imageIn(row), findsOneWidget);
    await app.tapText('Aspirin');
    expect(find.bySemanticsLabel('Photo of Aspirin'), findsOneWidget);
  });

  appTest('closing the form keeps the old photo', (app) async {
    app.addPhoto('old.jpg');
    await app.open(_withPhoto());
    await app.tab('Medications');
    await app.tapText('Aspirin');
    for (final choice in ['Choose from your photos', 'Remove photo']) {
      await app.tapText('Edit');
      await app.tapText('Change or remove photo');
      await app.tapText(choice);
      await app.tap(find.byTooltip('Close'));
      expect(app.photoDir.listSync().single.path, endsWith('/old.jpg'));
    }

    await app.tapText('Edit');
    await app.tapText('Change or remove photo');
    await app.tapText('Remove photo');
    expect(find.text('Add a photo'), findsOneWidget);
    await app.tapText('Save');
    expect(app.photoDir.listSync(), isEmpty);
    expect(app.med('Aspirin').photo, isEmpty);
  });

  appTest('without access to the camera it says how to allow it', (app) async {
    picker.error = PlatformException(code: 'camera_access_denied');
    await app.open(AppData());
    await app.tapText('Add medication');
    await app.tapText('Add a photo');
    await app.tapText('Take a photo');
    expect(find.textContaining('turn on Camera'), findsOneWidget);
    await app.tapText('OK');

    picker.error = PlatformException(code: 'other');
    await app.tapText('Add a photo');
    await app.tapText('Take a photo');
    expect(find.textContaining('Could not get the photo'), findsOneWidget);
    expect(find.text('Add a photo'), findsOneWidget);
  });

  appTest('a missing or broken photo falls back to the icon', (app) async {
    await app.open(_withPhoto());
    expect(imageIn(row), findsNothing);
    expect(find.byIcon(Icons.medication_outlined), findsWidgets);
    await app.tapText('Aspirin');
    expect(find.bySemanticsLabel('Photo of Aspirin'), findsNothing);

    app.addPhoto('old.jpg', [1, 2, 3]);
    await app.store.refresh();
    await app.loadPhotos();
    expect(
      find.descendant(
        of: row,
        matching: find.byIcon(Icons.medication_outlined),
      ),
      findsOneWidget,
    );
    expect(File('${app.photoDir.path}/old.jpg').existsSync(), isTrue);
  });

  appTest('a note on a dose shows on Today and in History', (app) async {
    await app.open(AppData(meds: {'aspirin': testMed('Aspirin')}));
    await app.tapText('Aspirin');
    expect(find.text('Add a note'), findsNothing);
    await app.tapText('Taken now');
    await app.tapText('Aspirin');
    await app.tapText('Add a note');
    await app.type(find.byType(TextField), '  felt\n dizzy ');
    await app.tapText('Save note');
    expect(find.text('Note: felt dizzy'), findsOneWidget);
    await app.tab('History');
    await app.tapText('Aspirin');
    await app.tapText('Change note');
    await app.type(find.byType(TextField), '');
    await app.tapText('Save note');
    expect(find.textContaining('Note:'), findsNothing);
    expect(app.store.data.logs.values.single.status, DoseStatus.taken);
  });

  appTest('an as-needed dose can have a note', (app) async {
    await app.open(
      AppData(
        meds: {
          'ibuprofen': testMed('Ibuprofen', frequency: Frequency.asNeeded),
        },
      ),
    );
    await app.tapText('Log a dose');
    await app.tap(find.byTooltip('Add a note for Ibuprofen'));
    await app.type(find.byType(TextField), 'Headache');
    await app.tapText('Save note');
    expect(find.textContaining('Note: Headache'), findsOneWidget);
    await app.tab('History');
    await app.tap(find.byTooltip('Change the note for Ibuprofen'));
    expect(find.text('Headache'), findsOneWidget);
  });
}
