import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../models/visit.dart';
import '../services/visit_sync_controller.dart';

/// Form screen for logging a new shop visit (shop name, outcome, note,
/// and optional shop-front photo).
class LogVisitScreen extends StatefulWidget {
  const LogVisitScreen({super.key, required this.controller});

  final VisitSyncController controller;

  @override
  State<LogVisitScreen> createState() => _LogVisitScreenState();
}

class _LogVisitScreenState extends State<LogVisitScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _shopNameController = TextEditingController();
  final TextEditingController _noteController = TextEditingController();
  final ImagePicker _picker = ImagePicker();

  VisitOutcome _selectedOutcome = VisitOutcome.orderPlaced;
  String? _photoBase64;
  Uint8List? _photoBytes;
  bool _saving = false;
  String? _photoError;

  @override
  void dispose() {
    _shopNameController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto(ImageSource source) async {
    setState(() => _photoError = null);
    try {
      final XFile? file = await _picker.pickImage(
        source: source,
        maxWidth: 480,
        maxHeight: 480,
        imageQuality: 55,
      );
      if (file == null) return;

      final bytes = await file.readAsBytes();
      // Keep local JSON storage lightweight across restarts on mobile & web.
      if (bytes.lengthInBytes > 350 * 1024) {
        if (!mounted) return;
        setState(() {
          _photoError = 'Please choose a smaller image (under 350 KB).';
        });
        return;
      }

      if (!mounted) return;
      setState(() {
        _photoBytes = bytes;
        _photoBase64 = base64Encode(bytes);
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _photoError = 'Could not capture photo: $error';
      });
    }
  }

  /// Generates a lightweight shop-front sample image in memory so reviewers on
  /// web/emulators without a camera can still test photo attachment & persistence.
  Future<void> _attachSamplePhoto() async {
    setState(() => _photoError = null);
    final shopLabel = _shopNameController.text.trim().isEmpty
        ? 'SHOP FRONT'
        : _shopNameController.text.trim().toUpperCase();

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    const size = Size(320, 200);

    // Sky & pavement
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, size.height),
      Paint()..color = const Color(0xFFE0F2FE),
    );
    canvas.drawRect(
      Rect.fromLTWH(0, 165, size.width, 35),
      Paint()..color = const Color(0xFF94A3B8),
    );

    // Storefront wall
    canvas.drawRect(
      const Rect.fromLTWH(40, 40, 240, 125),
      Paint()..color = const Color(0xFFFEF3C7),
    );

    // Striped awning
    for (var i = 0; i < 8; i++) {
      canvas.drawRect(
        Rect.fromLTWH(34 + i * 31.5, 40, 31.5, 28),
        Paint()
          ..color = i.isEven
              ? const Color(0xFF0F766E)
              : const Color(0xFFFFFFFF),
      );
    }

    // Window & door
    canvas.drawRect(
      const Rect.fromLTWH(64, 86, 100, 56),
      Paint()..color = const Color(0xFFBAE6FD),
    );
    canvas.drawRect(
      const Rect.fromLTWH(188, 86, 62, 79),
      Paint()..color = const Color(0xFF78350F),
    );

    // Sign text
    final builder = ui.ParagraphBuilder(
      ui.ParagraphStyle(textAlign: TextAlign.center, maxLines: 1),
    )
      ..pushStyle(
        ui.TextStyle(
          color: const Color(0xFF0F172A),
          fontSize: 13,
          fontWeight: FontWeight.bold,
        ),
      )
      ..addText(shopLabel);
    final paragraph = builder.build()
      ..layout(const ui.ParagraphConstraints(width: 220));
    canvas.drawParagraph(paragraph, const Offset(50, 14));

    final picture = recorder.endRecording();
    final image = await picture.toImage(320, 200);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    if (byteData == null || !mounted) return;

    final bytes = byteData.buffer.asUint8List();
    setState(() {
      _photoBytes = bytes;
      _photoBase64 = base64Encode(bytes);
    });
  }

  Future<void> _saveVisit() async {
    if (_saving || !(_formKey.currentState?.validate() ?? false)) return;

    setState(() => _saving = true);
    await widget.controller.addVisit(
      shopName: _shopNameController.text,
      outcome: _selectedOutcome,
      note: _noteController.text,
      photoBase64: _photoBase64,
    );

    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Log Shop Visit'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: <Widget>[
                TextFormField(
                  key: const Key('shop_name_field'),
                  controller: _shopNameController,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Shop Name *',
                    hintText: 'e.g. Sri Sai Provision Store',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.store_rounded),
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Please enter the shop name';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 18),
                Text(
                  'Visit Outcome',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: VisitOutcome.values.map((outcome) {
                    return ChoiceChip(
                      key: Key('outcome_${outcome.name}'),
                      label: Text(outcome.label),
                      selected: _selectedOutcome == outcome,
                      onSelected: (_) {
                        setState(() => _selectedOutcome = outcome);
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 18),
                TextFormField(
                  key: const Key('note_field'),
                  controller: _noteController,
                  maxLines: 3,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Visit Note',
                    hintText: 'Order details, stock observations, or follow-up reminder',
                    alignLabelWithHint: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  'Shop Front Photo (Optional)',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 8),
                if (_photoBytes != null) ...<Widget>[
                  Stack(
                    alignment: Alignment.topRight,
                    children: <Widget>[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.memory(
                          _photoBytes!,
                          height: 180,
                          width: double.infinity,
                          fit: BoxFit.cover,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(8),
                        child: CircleAvatar(
                          backgroundColor: Colors.black54,
                          child: IconButton(
                            icon: const Icon(Icons.close, color: Colors.white),
                            onPressed: () {
                              setState(() {
                                _photoBytes = null;
                                _photoBase64 = null;
                              });
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                ],
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    if (!kIsWeb)
                      OutlinedButton.icon(
                        onPressed: () => _pickPhoto(ImageSource.camera),
                        icon: const Icon(Icons.camera_alt_outlined),
                        label: const Text('Take Photo'),
                      ),
                    OutlinedButton.icon(
                      onPressed: () => _pickPhoto(ImageSource.gallery),
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text(kIsWeb ? 'Upload Photo' : 'Gallery'),
                    ),
                    OutlinedButton.icon(
                      key: const Key('sample_photo_button'),
                      onPressed: _attachSamplePhoto,
                      icon: const Icon(Icons.auto_awesome_outlined),
                      label: const Text('Use Sample Photo'),
                    ),
                  ],
                ),
                if (_photoError != null) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    _photoError!,
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                ],
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  FilledButton.icon(
                    key: const Key('save_visit_button'),
                    onPressed: _saving ? null : _saveVisit,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(50),
                    ),
                    icon: _saving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.save_rounded),
                    label: Text(_saving ? 'Saving...' : 'Save Visit'),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Saves directly to device storage first. If there is no signal, it stays queued and retries automatically.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Colors.grey.shade700,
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
