import 'dart:io';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:open_file/open_file.dart';
import 'package:csv/csv.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  print('🟢 APP STARTING');
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MyTaxTrail',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        primarySwatch: Colors.teal,
        useMaterial3: true,
      ),
      home: const MyHomePage(title: 'Welcome to MyTaxTrail'),
    );
  }
}

class MyHomePage extends StatefulWidget {
  const MyHomePage({super.key, required this.title});
  final String title;

  @override
  State<MyHomePage> createState() => _MyHomePageState();
}

class Receipt {
  final String filename;
  final String receiptType;
  final String amount;
  final String date;
  final String otherInfo;
  final String taxReference;

  Receipt({
    required this.filename,
    required this.receiptType,
    required this.amount,
    required this.date,
    required this.otherInfo,
    this.taxReference = '',
  });

  Map<String, dynamic> toMap() {
    return {
      'filename': filename,
      'receiptType': receiptType,
      'amount': amount,
      'date': date,
      'otherInfo': otherInfo,
      'taxReference': taxReference,
    };
  }

  static Receipt fromMap(Map<String, dynamic> map) {
    return Receipt(
      filename: map['filename'] ?? '',
      receiptType: map['receiptType'] ?? '',
      amount: map['amount'] ?? '',
      date: map['date'] ?? '',
      otherInfo: map['otherInfo'] ?? '',
      taxReference: map['taxReference'] ?? '',
    );
  }
}

class _MyHomePageState extends State<MyHomePage> {
  final ImagePicker _picker = ImagePicker();
  String? _lastSavedImagePath;
  final List<Receipt> _receipts = [];
  final TextEditingController _taxRefController = TextEditingController();

  static const String _receiptsKey = 'receipts_list';
  static const String _taxRefKey = 'tax_reference';

  @override
  void initState() {
    super.initState();
    _initData();
  }

  @override
  void dispose() {
    _taxRefController.dispose();
    super.dispose();
  }

  Future<void> _initData() async {
    await _loadTaxReference();
    await _loadReceipts();
  }

  // ✅ iPad share popover anchor (safe on iPhone/Android too)
  Rect _shareOrigin() {
    final box = context.findRenderObject() as RenderBox;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  Future<void> _loadReceipts() async {
    final prefs = await SharedPreferences.getInstance();
    final receiptsJson = prefs.getStringList(_receiptsKey) ?? [];

    setState(() {
      _receipts.clear();
      for (var json in receiptsJson) {
        try {
          final receiptMap = Map<String, dynamic>.from(jsonDecode(json));
          _receipts.add(Receipt.fromMap(receiptMap));
        } catch (e) {
          print('Error loading receipt: $e');
        }
      }
    });
  }

  Future<void> _saveReceipts() async {
    final prefs = await SharedPreferences.getInstance();
    final receiptsJson = _receipts.map((receipt) => jsonEncode(receipt.toMap())).toList();
    await prefs.setStringList(_receiptsKey, receiptsJson);
  }

  Future<void> _loadTaxReference() async {
    final prefs = await SharedPreferences.getInstance();
    _taxRefController.text = prefs.getString(_taxRefKey) ?? '';
  }

  void _saveTaxReference(String value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_taxRefKey, value);
  }

  // ✅ Reset button flow
  Future<void> _confirmAndClearAllReceipts() async {
    final ok = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Permanently delete receipts?'),
            content: const Text(
              'These entries will be permanently deleted from this device.\n\n'
              'Please ensure you have already shared/sent your entries to your accountant '
              '(or saved them) before continuing.\n\n'
              'This will not delete anything already sent.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Delete'),
              ),
            ],
          ),
        ) ??
        false;

    if (!ok) return;

    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_receiptsKey);

    setState(() {
      _receipts.clear();
      _lastSavedImagePath = null;
    });

    await _exportToCSV(); // regenerates header-only CSV

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('All receipts deleted.')),
    );
  }

  Future<void> _captureAndSaveImage() async {
    print('🎉 CAPTURE BUTTON CLICKED!');
    try {
      final XFile? pickedFile = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 85,
      );

      if (pickedFile == null) {
        print('No image selected');
        return;
      }

      if (!mounted) return;

      Map<String, String>? labelData = await _showLabelDialog();
      if (labelData == null) {
        print('Dialog cancelled');
        return;
      }

      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final receiptType = labelData['receiptType']!.replaceAll(' ', '_');
      final fileName = '${receiptType}_$timestamp.jpg';
      final directory = await getApplicationDocumentsDirectory();
      final savedImagePath = '${directory.path}/$fileName';

      await File(pickedFile.path).copy(savedImagePath);

      final receipt = Receipt(
        filename: fileName,
        receiptType: labelData['receiptType']!,
        amount: labelData['amount']!,
        date: labelData['date']!,
        otherInfo: labelData['otherInfo']!,
        taxReference: _taxRefController.text,
      );

      setState(() {
        _lastSavedImagePath = savedImagePath;
        _receipts.add(receipt);
      });

      await _saveReceipts();
      await _exportToCSV();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Saved: $fileName')),
        );
      }
    } catch (e) {
      print('Error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e')),
        );
      }
    }
  }

  Future<Map<String, String>?> _showLabelDialog() async {
    final typeController = TextEditingController();
    final amountController = TextEditingController();
    final dateController = TextEditingController(
      text: DateTime.now().toString().split(' ')[0],
    );
    final otherController = TextEditingController();

    return showDialog<Map<String, String>>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('Receipt Details'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: typeController,
                  decoration: const InputDecoration(
                    labelText: 'Type (Meal, Travel)',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: amountController,
                  decoration: const InputDecoration(labelText: 'Amount'),
                  keyboardType: TextInputType.number,
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: dateController,
                  decoration: const InputDecoration(labelText: 'Date'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: otherController,
                  decoration: const InputDecoration(labelText: 'Notes'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () {
                Navigator.of(context).pop({
                  'receiptType': typeController.text.isEmpty ? 'Receipt' : typeController.text,
                  'amount': amountController.text,
                  'date': dateController.text,
                  'otherInfo': otherController.text,
                });
              },
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _exportToCSV() async {
    try {
      List<List<dynamic>> rows = [
        ['Tax Ref', 'File', 'Type', 'Amount', 'Date', 'Notes']
      ];
      for (var r in _receipts) {
        rows.add([
          r.taxReference,
          r.filename,
          r.receiptType,
          r.amount,
          r.date,
          r.otherInfo,
        ]);
      }
      final csv = const ListToCsvConverter().convert(rows);
      final directory = await getApplicationDocumentsDirectory();
      final csvPath = '${directory.path}/taxtrail_receipts.csv';
      await File(csvPath).writeAsString(csv);
      print('CSV exported');
    } catch (e) {
      print('Error exporting CSV: $e');
    }
  }

  Future<void> _shareLastImage() async {
    print('🎉 SHARE IMAGE CLICKED!');
    if (_lastSavedImagePath != null) {
      await Share.shareXFiles(
        [XFile(_lastSavedImagePath!)],
        sharePositionOrigin: _shareOrigin(),
      );
    } else {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No image to share yet')),
        );
      }
    }
  }

  Future<void> _openLastImage() async {
    print('🎉 OPEN IMAGE CLICKED!');
    if (_lastSavedImagePath != null) {
      await OpenFile.open(_lastSavedImagePath!);
    } else {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No image to open yet')),
        );
      }
    }
  }

  Future<void> _shareCSV() async {
    print('🎉 SHARE CSV CLICKED!');
    final dir = await getApplicationDocumentsDirectory();
    final path = '${dir.path}/taxtrail_receipts.csv';
    if (await File(path).exists()) {
      await Share.shareXFiles(
        [XFile(path)],
        sharePositionOrigin: _shareOrigin(),
      );
    } else {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No CSV to share yet')),
        );
      }
    }
  }

  Future<void> _shareLastImageAndCSV() async {
    print('🎉 SHARE ALL CLICKED!');
    if (_lastSavedImagePath == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No image to share yet')),
        );
      }
      return;
    }
    final dir = await getApplicationDocumentsDirectory();
    final csvPath = '${dir.path}/taxtrail_receipts.csv';
    if (await File(csvPath).exists()) {
      await Share.shareXFiles(
        [
          XFile(_lastSavedImagePath!),
          XFile(csvPath),
        ],
        sharePositionOrigin: _shareOrigin(),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
        title: Text(widget.title),
        elevation: 2,
      ),
      body: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Tax Reference Section
            Container(
              color: Colors.grey[100],
              padding: const EdgeInsets.all(20.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Tax Reference',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Colors.teal,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _taxRefController,
                    decoration: InputDecoration(
                      hintText: 'Enter your tax reference...',
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      contentPadding: const EdgeInsets.all(16),
                    ),
                    onChanged: _saveTaxReference,
                  ),
                ],
              ),
            ),

            // Features Section
            Padding(
              padding: const EdgeInsets.all(20.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'MyTaxTrail Features',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Colors.teal,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _buildFeatureRow('✅ Unlimited Receipts'),
                  _buildFeatureRow('✅ CSV Export'),
                  _buildFeatureRow('✅ Secure Local Storage'),
                  _buildFeatureRow('✅ Easy Sharing'),
                ],
              ),
            ),

            // Action Buttons
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Quick Actions',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Colors.teal,
                    ),
                  ),
                  const SizedBox(height: 16),

                  SizedBox(
                    width: double.infinity,
                    height: 56,
                    child: ElevatedButton.icon(
                      onPressed: _captureAndSaveImage,
                      icon: const Icon(Icons.camera_alt, size: 24),
                      label: const Text('Capture Receipt', style: TextStyle(fontSize: 16)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.teal,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  SizedBox(
                    width: double.infinity,
                    height: 56,
                    child: ElevatedButton.icon(
                      onPressed: _shareLastImage,
                      icon: const Icon(Icons.share, size: 24),
                      label: const Text('Share Last Image', style: TextStyle(fontSize: 16)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.blue,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  SizedBox(
                    width: double.infinity,
                    height: 56,
                    child: ElevatedButton.icon(
                      onPressed: _openLastImage,
                      icon: const Icon(Icons.image, size: 24),
                      label: const Text('Open Last Image', style: TextStyle(fontSize: 16)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.orange,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  SizedBox(
                    width: double.infinity,
                    height: 56,
                    child: ElevatedButton.icon(
                      onPressed: _shareCSV,
                      icon: const Icon(Icons.table_chart, size: 24),
                      label: const Text('Share CSV File', style: TextStyle(fontSize: 16)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.green,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  SizedBox(
                    width: double.infinity,
                    height: 56,
                    child: ElevatedButton.icon(
                      onPressed: _shareLastImageAndCSV,
                      icon: const Icon(Icons.send, size: 24),
                      label: const Text('Share All (Image + CSV)', style: TextStyle(fontSize: 16)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.purple,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // ✅ Reset button
                  SizedBox(
                    width: double.infinity,
                    height: 56,
                    child: ElevatedButton.icon(
                      onPressed: _confirmAndClearAllReceipts,
                      icon: const Icon(Icons.delete_forever, size: 24),
                      label: const Text('Clear Receipts', style: TextStyle(fontSize: 16)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.red,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 24),

            // Receipts List Section
            Padding(
              padding: const EdgeInsets.all(20.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Your Receipts',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: Colors.teal,
                        ),
                      ),
                      Text(
                        '${_receipts.length} receipts',
                        style: TextStyle(fontSize: 14, color: Colors.grey[600]),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  _receipts.isEmpty
                      ? Container(
                          padding: const EdgeInsets.all(40),
                          decoration: BoxDecoration(
                            color: Colors.grey[100],
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Center(
                            child: Column(
                              children: [
                                Icon(Icons.receipt_long, size: 64, color: Colors.grey),
                                SizedBox(height: 16),
                                Text(
                                  'No receipts yet',
                                  style: TextStyle(
                                    fontSize: 16,
                                    color: Colors.grey,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                SizedBox(height: 8),
                                Text(
                                  'Tap "Capture Receipt" to get started!',
                                  style: TextStyle(fontSize: 14, color: Colors.grey),
                                ),
                              ],
                            ),
                          ),
                        )
                      : ListView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: _receipts.length,
                          itemBuilder: (context, index) {
                            final receipt = _receipts[index];
                            return Card(
                              margin: const EdgeInsets.only(bottom: 12),
                              elevation: 2,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: ListTile(
                                contentPadding: const EdgeInsets.all(16),
                                leading: Container(
                                  width: 48,
                                  height: 48,
                                  decoration: BoxDecoration(
                                    color: Colors.teal.withOpacity(0.1),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: const Icon(Icons.receipt_long, color: Colors.teal),
                                ),
                                title: Text(
                                  receipt.receiptType,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                  ),
                                ),
                                subtitle: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const SizedBox(height: 4),
                                    Text('Amount: ${receipt.amount}', style: const TextStyle(fontSize: 14)),
                                    Text(
                                      'Date: ${receipt.date}',
                                      style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                                    ),
                                    if (receipt.otherInfo.isNotEmpty)
                                      Text(
                                        'Notes: ${receipt.otherInfo}',
                                        style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                                      ),
                                  ],
                                ),
                                trailing: IconButton(
                                  icon: const Icon(Icons.delete, color: Colors.red),
                                  onPressed: () async {
                                    setState(() {
                                      _receipts.removeAt(index);
                                    });
                                    await _saveReceipts();
                                    await _exportToCSV();
                                    if (!mounted) return;
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text('Receipt deleted'),
                                        duration: Duration(seconds: 2),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            );
                          },
                        ),
                ],
              ),
            ),

            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }

  Widget _buildFeatureRow(String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Text(
        text,
        style: const TextStyle(fontSize: 15, color: Colors.black87),
      ),
    );
  }
}