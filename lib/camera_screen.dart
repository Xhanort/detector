import 'dart:io';
import 'dart:typed_data';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_object_detection/google_mlkit_object_detection.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'analysis_screen.dart';

class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key});

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen> with WidgetsBindingObserver {
  CameraController? _cameraController;
  ObjectDetector? _objectDetector;
  bool _isLoaded = false;
  List<DetectedObject> _detectedObjects = [];
  bool _isBusy = false;

  final DetectionMode _detectionMode = DetectionMode.stream;
  final bool _canClassify = true;
  final bool _canTrack = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initialize();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cameraController?.dispose();
    _objectDetector?.close();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_cameraController == null || !_cameraController!.value.isInitialized) return;

    if (state == AppLifecycleState.inactive) {
      _cameraController?.dispose();
    } else if (state == AppLifecycleState.resumed) {
      _initializeCamera();
    }
  }

  Future<void> _initialize() async {
    await _initializeObjectDetector();
    await _initializeCamera();
    if (mounted) setState(() => _isLoaded = true);
  }

  Future<void> _initializeCamera() async {
    final cameras = await availableCameras();
    _cameraController = CameraController(cameras[0], ResolutionPreset.medium, enableAudio: false);
    await _cameraController!.initialize();
    await _cameraController!.setFlashMode(FlashMode.off);
    _cameraController!.startImageStream(_runInferenceOnStream);
  }

  Future<void> _initializeObjectDetector() async {
    final modelPath = await _getAssetPath('assets/best_float16.tflite');
    final options = LocalObjectDetectorOptions(
      mode: _detectionMode,
      modelPath: modelPath,
      classifyObjects: _canClassify,
      multipleObjects: _canTrack,
    );
    _objectDetector = ObjectDetector(options: options);
  }

  Future<String> _getAssetPath(String asset) async {
    final path = p.join((await getApplicationSupportDirectory()).path, asset);
    await Directory(p.dirname(path)).create(recursive: true);
    final file = File(path);
    if (!await file.exists()) {
      final byteData = await rootBundle.load(asset);
      await file.writeAsBytes(
        byteData.buffer.asUint8List(byteData.offsetInBytes, byteData.lengthInBytes),
      );
    }
    return file.path;
  }

  Future<void> _runInferenceOnStream(CameraImage cameraImage) async {
    if (_isBusy || _objectDetector == null || !_cameraController!.value.isInitialized) return;

    _isBusy = true;
    final inputImage = _inputImageFromCameraImage(cameraImage);
    if (inputImage != null) {
      try {
        final objects = await _objectDetector!.processImage(inputImage);
        if (mounted) {
          setState(() => _detectedObjects = objects);
        }
      } catch (e) {
        debugPrint("Error processing image: $e");
      }
    }
    _isBusy = false;
  }

  InputImage? _inputImageFromCameraImage(CameraImage image) {
    final camera = _cameraController!.description;
    final sensorOrientation = camera.sensorOrientation;

    InputImageRotation rotation = InputImageRotation.rotation0deg;
    if (Platform.isIOS) {
      rotation = InputImageRotationValue.fromRawValue(sensorOrientation) ?? InputImageRotation.rotation0deg;
    } else if (Platform.isAndroid) {
      var rotationCompensation = (sensorOrientation + 270) % 360;
      rotation = InputImageRotationValue.fromRawValue(rotationCompensation) ?? InputImageRotation.rotation0deg;
    }

    if (image.planes.length != 3) return null;

    return InputImage.fromBytes(
      bytes: _concatenatePlanes(image.planes),
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: rotation,
        format: InputImageFormat.yuv420,
        bytesPerRow: image.planes[0].bytesPerRow,
      ),
    );
  }

  Uint8List _concatenatePlanes(List<Plane> planes) {
    final WriteBuffer allBytes = WriteBuffer();
    for (final plane in planes) {
      allBytes.putUint8List(plane.bytes);
    }
    return allBytes.done().buffer.asUint8List();
  }

  Future<void> _takePicture() async {
    if (_cameraController == null || !_cameraController!.value.isInitialized) return;

    await _cameraController!.stopImageStream();
    try {
      final imageFile = await _cameraController!.takePicture();
      if (mounted) {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => AnalysisScreen(imagePath: imageFile.path),
          ),
        );
        _cameraController!.startImageStream(_runInferenceOnStream);
      }
    } catch (e) {
      debugPrint("Error taking picture: $e");
      if (mounted) {
        _cameraController!.startImageStream(_runInferenceOnStream);
      }
    }
  }

  List<Widget> _renderBoxes(BuildContext context) {
    if (_detectedObjects.isEmpty || _cameraController == null || !_cameraController!.value.isInitialized) return [];

    final screen = MediaQuery.of(context).size;
    final previewSize = _cameraController!.value.previewSize!;

    final double scaleX = screen.width / (Platform.isIOS ? previewSize.width : previewSize.height);
    final double scaleY = screen.height / (Platform.isIOS ? previewSize.height : previewSize.width);

    return _detectedObjects.map((object) {
      final box = object.boundingBox;
      final label = object.labels.isNotEmpty ? object.labels.first.text : 'N/A';
      final confidence = object.labels.isNotEmpty ? object.labels.first.confidence : 0.0;

      return Positioned(
        left: box.left * scaleX,
        top: box.top * scaleY,
        width: box.width * scaleX,
        height: box.height * scaleY,
        child: Container(
          decoration: BoxDecoration(
            border: Border.all(color: Colors.white, width: 2),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Align(
            alignment: Alignment.topLeft,
            child: Container(
              color: Colors.black.withOpacity(0.5),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: Text(
                "$label ${confidence.toStringAsFixed(2)}",
                style: const TextStyle(color: Colors.white, fontSize: 14),
              ),
            ),
          ),
        ),
      );
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    if (!_isLoaded || _cameraController == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return Scaffold(
      appBar: AppBar(title: const Text("Live Object Detection")),
      body: Stack(
        fit: StackFit.expand,
        children: [
          CameraPreview(_cameraController!),
          ..._renderBoxes(context),
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: Container(
              height: 120,
              color: Colors.black,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  IconButton(
                    icon: const Icon(Icons.people, color: Colors.white, size: 30),
                    onPressed: () {}, // TODO
                  ),
                  GestureDetector(
                    onTap: _takePicture,
                    child: Container(
                      width: 70,
                      height: 70,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 4),
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.flip_camera_ios, color: Colors.white, size: 30),
                    onPressed: () {}, // TODO
                  ),
                ],
              ),
            ),
          )
        ],
      ),
    );
  }
}
