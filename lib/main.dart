import 'package:flutter/material.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:http/http.dart' as http;
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  runApp(MyApp());
}

class MyApp extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'ReFineLife',
      theme: ThemeData(primarySwatch: Colors.green),
      home: HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  @override
  _HomePageState createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  XFile? _image;
  Map<String, dynamic>? _result;
  bool _loading = false;
  final ImagePicker _picker = ImagePicker();

  Future<void> pickImage() async {
    final picked = await _picker.pickImage(source: ImageSource.camera, maxWidth: 1024);
    if (picked == null) return;
    setState(() => _image = picked);
  }

  Future<void> analyze() async {
    if (_image == null) return;

    setState(() => _loading = true);

    final uri = Uri.parse("http://10.0.2.2:8000/predict"); // change for your setup
    final request = http.MultipartRequest('POST', uri);
    request.files.add(await http.MultipartFile.fromPath('file', _image!.path));

    final streamedResp = await request.send();
    final respStr = await streamedResp.stream.bytesToString();
    final jsonResp = jsonDecode(respStr);

    setState(() {
      _result = jsonResp;
      _loading = false;
    });

    // Save to Firestore (optional)
    await FirebaseFirestore.instance.collection('detections').add({
      'timestamp': FieldValue.serverTimestamp(),
      'predictions': jsonResp['predictions'],
      'image_url': jsonResp['image_url'],
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('ReFineLife AI Waste Sorter')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            _image == null
                ? Container(
              height: 200,
              color: Colors.grey[300],
              child: Center(child: Text('No image selected')),
            )
                : Image.file(File(_image!.path), height: 200),

            const SizedBox(height: 20),

            if (_loading)
              const CircularProgressIndicator()
            else ...[
              ElevatedButton.icon(
                onPressed: pickImage,
                icon: const Icon(Icons.camera_alt),
                label: const Text("Take Photo"),
              ),
              const SizedBox(height: 8),
              ElevatedButton.icon(
                onPressed: analyze,
                icon: const Icon(Icons.analytics),
                label: const Text("Analyze Waste"),
              ),
            ],

            const SizedBox(height: 16),

            if (_result != null) ...[
              Text("Prediction Result:", style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Text(
                jsonEncode(_result),
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 10),
              if (_result?['image_url'] != null)
                Image.network(_result!['image_url']),
            ],
          ],
        ),
      ),
    );
  }
}
