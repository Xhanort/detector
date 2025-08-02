import 'dart:io';
import 'package:flutter/material.dart';
import 'package:google_mlkit_object_detection/google_mlkit_object_detection.dart';

class AnalysisScreen extends StatefulWidget {
  final String imagePath;
  const AnalysisScreen({super.key, required this.imagePath});

  @override
  State<AnalysisScreen> createState() => _AnalysisScreenState();
}

class _AnalysisScreenState extends State<AnalysisScreen> {
  List<DetectedObject> _detectedObjects = [];
  bool _isLoading = true;
  Size? _imageSize;

  @override
  void initState() {
    super.initState();
    _analyzeImage();
  }

  Future<void> _analyzeImage() async {
    await _getImageSize(widget.imagePath);

    // ✅ Gunakan model default Google ML Kit
    final objectDetector = ObjectDetector(
      options: ObjectDetectorOptions(
        mode: DetectionMode.single,
        classifyObjects: true,
        multipleObjects: true,
      ),
    );

    final inputImage = InputImage.fromFilePath(widget.imagePath);
    final objects = await objectDetector.processImage(inputImage);

    if (mounted) {
      setState(() {
        _detectedObjects = objects;
        _isLoading = false;
      });
    }

    await objectDetector.close();
  }

  Future<void> _getImageSize(String path) async {
    final bytes = await File(path).readAsBytes();
    final decoded = await decodeImageFromList(bytes);
    setState(() {
      _imageSize = Size(decoded.width.toDouble(), decoded.height.toDouble());
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("Details")),
      body: _isLoading || _imageSize == null
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildImageWithBoxes(),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 24, 16, 8),
              child: Text(
                "Detected Objects:",
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ),
            _buildDetectedObjectList(),
          ],
        ),
      ),
    );
  }

  Widget _buildImageWithBoxes() {
    return FittedBox(
      child: SizedBox(
        width: _imageSize!.width,
        height: _imageSize!.height,
        child: Stack(
          children: [
            Image.file(File(widget.imagePath)),
            ..._detectedObjects.map((obj) {
              return Positioned(
                left: obj.boundingBox.left,
                top: obj.boundingBox.top,
                width: obj.boundingBox.width,
                height: obj.boundingBox.height,
                child: Container(
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.white, width: 2),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: Container(
                      color: Colors.black.withOpacity(0.5),
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                      child: Text(
                        obj.labels.isNotEmpty
                            ? "${obj.labels.first.text} ${obj.labels.first.confidence.toStringAsFixed(2)}"
                            : "Object",
                        style: const TextStyle(color: Colors.white, fontSize: 12),
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ],
        ),
      ),
    );
  }

  Widget _buildDetectedObjectList() {
    if (_detectedObjects.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(horizontal: 16),
        child: Text("Tidak ada objek terdeteksi."),
      );
    }

    return ListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: _detectedObjects.length,
      itemBuilder: (context, index) {
        final object = _detectedObjects[index];
        final label = object.labels.isNotEmpty ? object.labels.first : null;

        return Container(
          color: Colors.grey[200],
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(label?.text.toUpperCase() ?? "OBJECT", style: const TextStyle(fontWeight: FontWeight.bold)),
              Text(label != null ? label.confidence.toStringAsFixed(2) : "-"),
            ],
          ),
        );
      },
    );
  }
}
