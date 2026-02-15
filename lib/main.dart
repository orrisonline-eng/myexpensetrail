/*
  MyExpenseTrail
  --------------
  Entry point for the MyExpenseTrail application.

  Purpose:
  - App bootstrap and global configuration
  - Initialises Flutter bindings
  - Sets up In-App Purchases (Pro features)
  - Launches the main application widget
  Project: ExpenseTrail
*/

import 'dart:io';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'purchase_service.dart'; // Your purchase handling
import 'pro_limits.dart'; // Your limits handling
import 'package:path_provider/path_provider.dart';
import 'package:csv/csv.dart';
// ignore: unused_import
import 'package:printing/printing.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';
import 'package:image_picker/image_picker.dart';
import 'package:open_file/open_file.dart';
import 'dart:convert';
import 'legal_links.dart';
import 'package:url_launcher/url_launcher.dart';



void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MyExpenseTrailApp());
}

class MyExpenseTrailApp extends StatelessWidget {
  const MyExpenseTrailApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MyExpenseTrail',
      theme: ThemeData(primarySwatch: Colors.teal, useMaterial3: true),
      home: const MyHomePage(title: 'Welcome to MyExpenseTrail'),
    );
  }
}

class MyHomePage extends StatefulWidget {
  const MyHomePage({super.key, required this.title});
  final String title;

  @override
  State<MyHomePage> createState() => _MyHomePageState();
}

class _MyHomePageState extends State<MyHomePage> {
  // ignore: unused_field
  bool _isProUser = false;
  final TextEditingController _employeeNumberController =
      TextEditingController();

  final List<Receipt> _receipts = [];
  String? _lastSavedImagePath;
  String _currency = '£';
  final List<String> _currencies = ['£', '\$', '€', '¥', '₹', 'R'];

  final ImagePicker _picker = ImagePicker();

  // Limits and export helpers
  // ignore: unused_field, constant_identifier_names
  static const int FREE_MONTHLY_ENTRIES = 5;
  // ignore: constant_identifier_names
  static const int FREE_CSV_PER_MONTH = 1;
  // ignore: constant_identifier_names
  static const int FREE_PDF_MONTH_INTERVAL = 3;

  static const String _kCsvMonthKey = 'csv_month';
  static const String _kCsvCountKey = 'csv_count';
  static const String _lastPdfDateKey = 'lastPdfDate';

  DateTime? _lastPdfDate;
  bool _devMode = false;

  @override
  void initState() {
    super.initState();
    _initApp();
  }

  Future<void> _initApp() async {
    await PurchaseService.instance.initialize();
    bool isPro = await ProLimits.isPro();
    setState(() {
      _isProUser = isPro;
    });
    await _loadAllData();
  }

  Future<void> _loadAllData() async {
    final prefs = await SharedPreferences.getInstance();
    final lastPdfStr = prefs.getString(_lastPdfDateKey);
    if (lastPdfStr != null) _lastPdfDate = DateTime.tryParse(lastPdfStr);
  }

  @override
  void dispose() {
    _employeeNumberController.dispose();
    super.dispose();
  }

  // ---------------- UI BUILD ----------------
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: GestureDetector(
          onLongPress: () {
            setState(() {
              _devMode = !_devMode;
            });
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(_devMode
                  ? '🔓 DEV MODE ON - All limits bypassed!'
                  : '🔒 Dev Mode OFF - Limits active'),
              backgroundColor: _devMode ? Colors.green : Colors.red,
              duration: const Duration(seconds: 2),
            ));
          },
          child: Text(widget.title),
        ),
        backgroundColor: Colors.teal,
          actions: [
  IconButton(
    // ignore: prefer_const_constructors
    icon: Icon(Icons.upgrade, color: Colors.white),
    tooltip: 'Upgrade to Pro',
    onPressed: () => _showUpgrade(
      'Upgrade to Pro for unlimited CSV exports and PDF reports!'
    ),
  ),
  DropdownButton<String>(
    value: _currency,
    dropdownColor: Colors.teal,
    iconEnabledColor: Colors.white,
    underline: const SizedBox(),
    items: _currencies
        .map((c) => DropdownMenuItem(
              value: c,
              child: Text(c,
                  style: const TextStyle(
                      color: Colors.white, fontSize: 18)),
            ))
        .toList(),
     onChanged: (value) {
        if (value != null) {
          setState(() {
            _currency = value;
          });
        }
      },
    ),
    const SizedBox(width: 8),
],
      ),
      body: SingleChildScrollView(
        child: Column(
          children: [
            _employeeNumberSection(),
            _actionButtons(),
            const SizedBox(height: 16),
            _receiptSection(),
            const LegalLinks(),
          ],
        ),
      ),
    );
  }

  // ---------------- Employee Number Section ----------------
  Widget _employeeNumberSection() => Container(
        color: Colors.grey[100],
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text(
            'Employee Number',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: Colors.teal,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _employeeNumberController,
            decoration: InputDecoration(
              hintText: 'Enter your Employee Number...',
              filled: true,
              fillColor: Colors.white,
              border:
                  OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            ),
          ),
        ]),
      );

  // ---------------- Action Buttons ----------------
  Widget _actionButtons() => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Quick Actions',
              style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Colors.teal)),
          const SizedBox(height: 16),
          _fullWidthBtn(Icons.camera_alt, 'Capture Receipt',
              _captureAndSaveImage, Colors.teal),
          _fullWidthBtn(Icons.file_download, 'Export Receipt CSV',
              _exportReceiptCsv, Colors.blue),
          _fullWidthBtn(Icons.image, 'Open Last Receipt Image', _openLastImage,
              Colors.orange),
          const SizedBox(height: 12),
          _fullWidthBtn(Icons.picture_as_pdf, 'Export PDF Report',
              _generatePdfReport, Colors.black),
        ]),
      );

  Widget _fullWidthBtn(IconData ic, String txt, VoidCallback fn, Color col) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: SizedBox(
          width: double.infinity,
          height: 56,
          child: ElevatedButton.icon(
            onPressed: fn,
            icon: Icon(ic),
            label: Text(txt),
            style: ElevatedButton.styleFrom(
              backgroundColor: col,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ),
      );

  // ---------------- Receipt List Section ----------------
  Widget _receiptSection() => _genericListSection(
        title: 'Your Receipts',
        count: _receipts.length,
        emptyHint: 'Tap "Capture Receipt" to get started!',
        child: ListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: _receipts.length,
          itemBuilder: (_, i) {
            final r = _receipts[i];
            return _receiptTile(r, i);
          },
        ),
      );

  Widget _receiptTile(Receipt r, int idx) => Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: ListTile(
          leading: const Icon(Icons.receipt_long, color: Colors.teal),
          title: Text(r.receiptType,
              style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Amount: $_currency${r.amount}'),
              Text('Date: ${r.date}'),
              if (r.otherInfo.isNotEmpty)
                Text('Notes: ${r.otherInfo}',
                    style: const TextStyle(fontSize: 12)),
            ],
          ),
          trailing: IconButton(
            icon: const Icon(Icons.delete, color: Colors.red),
            onPressed: () async {
              setState(() => _receipts.removeAt(idx));
              await _saveReceipts();
              await _exportReceiptCsv();
            },
          ),
        ),
      );

  Widget _genericListSection(
      {required String title,
      required int count,
      required Widget child,
      required String emptyHint}) {
    final isEmpty = count == 0;
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text(title,
              style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Colors.teal)),
          Text('$_currency count', style: const TextStyle(color: Colors.grey)),
        ]),
        const SizedBox(height: 16),
        if (isEmpty)
          Container(
            padding: const EdgeInsets.all(40),
            decoration: BoxDecoration(
                color: Colors.grey[100],
                borderRadius: BorderRadius.circular(12)),
            child: Column(
              children: [
                Icon(Icons.insert_drive_file,
                    size: 64, color: Colors.grey[400]),
                const SizedBox(height: 16),
                Text(emptyHint,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.grey)),
              ],
            ),
          )
        else
          child,
      ]),
    );
  }

  // ---------------- Capture Receipt Image ----------------
  Future<void> _captureAndSaveImage() async {
    try {
      final XFile? picked =
          await _picker.pickImage(source: ImageSource.camera, imageQuality: 85);
      if (picked == null) return;

      final data = await _showExpenseDialog();
      if (data == null) return;

      final dir = await getApplicationDocumentsDirectory();
      final ts = DateTime.now().millisecondsSinceEpoch;
      final fileBase = data['receiptType']!.replaceAll(' ', '_');
      final fileName = '${fileBase}_$ts.jpg';
      final savedPath = '${dir.path}/$fileName';
      await File(picked.path).copy(savedPath);

      final rec = Receipt(
        filename: fileName,
        receiptType: data['receiptType']!,
        amount: data['amount']!,
        date: data['date']!,
        otherInfo: data['otherInfo']!,
      );

      setState(() {
        _receipts.add(rec);
        _lastSavedImagePath = savedPath;
      });

      await _saveReceipts();
      // ignore: use_build_context_synchronously
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Saved: $_currency $fileName')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Error: $_currency $e')));
    }
  }

  Future<Map<String, String>?> _showExpenseDialog() async {
    final type = TextEditingController();
    final amt = TextEditingController();
    final date =
        TextEditingController(text: DateTime.now().toString().split(' ')[0]);
    final notes = TextEditingController();

    return showDialog<Map<String, String>>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Receipt Details'),
        content: SingleChildScrollView(
          child: Column(children: [
            TextField(
                controller: type,
                decoration: const InputDecoration(labelText: 'Type')),
            TextField(
                controller: amt,
                decoration: const InputDecoration(labelText: 'Amount'),
                keyboardType: TextInputType.number),
            TextField(
                controller: date,
                decoration: const InputDecoration(labelText: 'Date')),
            TextField(
                controller: notes,
                decoration: const InputDecoration(labelText: 'Notes')),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(context, {
              'receiptType': type.text.isEmpty ? 'Receipt' : type.text,
              'amount': amt.text,
              'date': date.text,
              'otherInfo': notes.text,
            }),
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  // ---------------- Export CSV ----------------
  Future<void> _exportReceiptCsv() async {
    if (!_devMode && !await _canExportCsv()) {
      _showCsvLimitReachedDialog('expenses');
      return;
    }
    try {
      final rows = <List<dynamic>>[
        ['File', 'Type', 'Amount', 'Date', 'Notes']
      ];
      for (var r in _receipts) {
        rows.add([r.filename, r.receiptType, r.amount, r.date, r.otherInfo]);
      }
      final csv = const ListToCsvConverter().convert(rows);
      final dir = await getApplicationDocumentsDirectory();
      await File('${dir.path}/expense_receipts.csv').writeAsString(csv);
      if (!_devMode) await _incrementCsvExportCount();
    } catch (e) {
      // ignore: avoid_print
      print('CSV error: $e');
    }
  }

  // ignore: unused_element
  Future<void> _shareCSV(String filename) async {
    final dir = await getApplicationDocumentsDirectory();
    final path = '${dir.path}/$filename';
    if (await File(path).exists()) {
      await Share.shareXFiles([XFile(path)],
          sharePositionOrigin: _shareOrigin());
    } else {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('File not found')));
    }
  }

  // ---------------- Generate PDF Report ----------------
  Future<void> _generatePdfReport() async {
    if (!_canGeneratePdf()) {
      _showPdfLimitDialog();
      return;
    }

    final pdf = pw.Document();

    double totalExpenses = 0;
    for (final r in _receipts) {
      totalExpenses += double.tryParse(r.amount) ?? 0;
    }

    final netProfit = -totalExpenses; // No income in this app

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (pw.Context context) {
          return [
            pw.Header(
              level: 0,
              child: pw.Text(
                'ExpenseTrail Expense Report',
                style:
                    pw.TextStyle(fontSize: 24, fontWeight: pw.FontWeight.bold),
              ),
            ),
            pw.SizedBox(height: 8),
            pw.Text('Generated: ${DateTime.now().toString().split('.')[0]}'),
            pw.SizedBox(height: 20),
            pw.Container(
              padding: const pw.EdgeInsets.all(12),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey),
                borderRadius: pw.BorderRadius.circular(8),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text('SUMMARY',
                      style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                  pw.SizedBox(height: 8),
                  pw.Text(
                      'Total Expenses: $_currency${totalExpenses.toStringAsFixed(2)}'),
                  pw.Divider(),
                  pw.Text(
                      'Net Profit: $_currency${netProfit.toStringAsFixed(2)}',
                      style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                ],
              ),
            ),
            pw.SizedBox(height: 20),
            pw.Header(
                level: 1,
                child: pw.Text('Expenses (${_receipts.length} entries)')),
            if (_receipts.isEmpty)
              pw.Text('No expenses recorded.')
            else
              // ignore: deprecated_member_use
              pw.Table.fromTextArray(
                headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                headers: ['Date', 'Type', 'Amount', 'Info'],
                data: _receipts
                    .map((r) => [
                          r.date,
                          r.receiptType,
                          '$_currency${r.amount}',
                          r.otherInfo,
                        ])
                    .toList(),
              ),
          ];
        },
      ),
    );

    final dir = await getApplicationDocumentsDirectory();
    final filename =
        'ExpenseTrail_Report_${DateTime.now().millisecondsSinceEpoch}.pdf';
    final filepath = '${dir.path}/$filename';
    final file = File(filepath);
    await file.writeAsBytes(await pdf.save());

    _lastPdfDate = DateTime.now();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_lastPdfDateKey, _lastPdfDate!.toIso8601String());

    await Share.shareXFiles([XFile(filepath)],
        subject: 'ExpenseTrail Expense Report',
        text: 'Please find my expense report attached.',
        sharePositionOrigin: _shareOrigin());

    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('PDF report generated!')));
  }

  // ---------------- Limit and dialog helpers ----------------
  Future<bool> _canExportCsv() async {
    if (_devMode) return true;
    final prefs = await SharedPreferences.getInstance();
    final currentMonth = _currentMonthKey();
    final savedMonth = prefs.getString(_kCsvMonthKey);
    int count = prefs.getInt(_kCsvCountKey) ?? 0;
    if (savedMonth != currentMonth) {
      await prefs.setString(_kCsvMonthKey, currentMonth);
      await prefs.setInt(_kCsvCountKey, 0);
      return true;
    }
    return count < FREE_CSV_PER_MONTH;
  }

  String _currentMonthKey() {
    final now = DateTime.now();
    return '${now.year}-${now.month}';
  }

  Future<void> _incrementCsvExportCount() async {
    final prefs = await SharedPreferences.getInstance();
    final currentMonth = _currentMonthKey();
    final savedMonth = prefs.getString(_kCsvMonthKey);
    if (savedMonth != currentMonth) {
      await prefs.setString(_kCsvMonthKey, currentMonth);
      await prefs.setInt(_kCsvCountKey, 0);
    }
    final currentCount = prefs.getInt(_kCsvCountKey) ?? 0;
    await prefs.setInt(_kCsvCountKey, currentCount + 1);
  }

  bool _canGeneratePdf() {
    if (_devMode) return true;
    if (_lastPdfDate == null) return true;
    final now = DateTime.now();
    final monthsSinceLastPdf = (now.year - _lastPdfDate!.year) * 12 +
        (now.month - _lastPdfDate!.month);
    return monthsSinceLastPdf >= FREE_PDF_MONTH_INTERVAL;
  }

  void _showCsvLimitReachedDialog(String what) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Usage limit reached'),
        content: Text(
            'You have reached your CSV export limit for this month.\n\nTo continue sharing $what as CSV, please upgrade.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Upgrade flow coming soon!')));
            },
            child: const Text('Upgrade'),
          ),
        ],
      ),
    );
  }

  void _showUpgrade(String msg, {bool isFromUpgrade = false}) {
  // Don't show upgrade dialog if we're already showing one from an upgrade attempt
  if (isFromUpgrade) {
    // Maybe show a different message or just return
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Already showing upgrade options')),
    );
    return;
  }

  showDialog(
    context: context,
    builder: (_) => AlertDialog(
      title: const Text('Upgrade to Pro'),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(msg),
            const SizedBox(height: 16),
            const Text(
              'MyExpenseTrail Pro – \$2.99 per month',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text(
              'Auto-renewable subscription.\n'
              'Payment will be charged to your Apple ID account at confirmation of purchase.\n'
              'Subscription renews automatically unless cancelled at least 24 hours before the end of the current period.\n'
              'You can manage or cancel your subscription in your App Store account settings.',
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () {
                // Make sure termsUrl is defined
                // ignore: prefer_const_declarations
                final termsUrl = 'https://your-terms-url.com'; // Define this properly
                launchUrl(Uri.parse(termsUrl));
              },
              child: const Text('Terms of Use'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Not now'),
        ),
        TextButton(
          onPressed: () async {
            Navigator.pop(context);
            await PurchaseService.instance.restorePurchases();
          },
          child: const Text('Restore'),
        ),
        ElevatedButton(
          onPressed: () {
            Navigator.pop(context);
            // This now passes true to prevent recursion
            _showUpgrade(
              'Upgrade to Pro for unlimited CSV exports and PDF reports!',
              isFromUpgrade: true,
            );
          },
          child: const Text('Upgrade'),
        ),
      ],
    ),
  );
}

  void _showPdfLimitDialog() {
    final nextAvailable = DateTime(
        _lastPdfDate!.year, _lastPdfDate!.month + FREE_PDF_MONTH_INTERVAL, 1);
    final monthName = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec'
    ][nextAvailable.month - 1];

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('PDF Limit Reached'),
        content: Text(
            'Free version allows 1 PDF report every $FREE_PDF_MONTH_INTERVAL months.\n\nYour next PDF will be available in $monthName ${nextAvailable.year}.\n\nUpgrade for unlimited reports!'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Upgrade flow coming soon!')));
            },
            child: const Text('Upgrade'),
          ),
        ],
      ),
    );
  }

  // ---------------- Utility ----------------
  Rect _shareOrigin() {
    final box = context.findRenderObject() as RenderBox;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  // ---------------- Open Last Image ----------------
  Future<void> _openLastImage() async {
    if (_lastSavedImagePath == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No image saved yet')),
      );
      return;
    }

    await OpenFile.open(_lastSavedImagePath!);
  }

  Future<void> _saveReceipts() async {
    final prefs = await SharedPreferences.getInstance();
    final list = _receipts.map((r) => r.toMap()).toList();
    prefs.setString('receipts', jsonEncode(list));
  }

  // ignore: unused_element
  Future<void> _loadReceipts() async {
    final prefs = await SharedPreferences.getInstance();
    final dataStr = prefs.getString('receipts');
    if (dataStr != null) {
      final List<dynamic> list = jsonDecode(dataStr);
      _receipts.clear();
      _receipts.addAll(list.map((e) => Receipt.fromMap(e)));
    }
  }
}

class Receipt {
  final String filename;
  final String receiptType;
  final String amount;
  final String date;
  final String otherInfo;

  Receipt({
    required this.filename,
    required this.receiptType,
    required this.amount,
    required this.date,
    required this.otherInfo,
  });

  Map<String, dynamic> toMap() => {
        'filename': filename,
        'receiptType': receiptType,
        'amount': amount,
        'date': date,
        'otherInfo': otherInfo,
      };

  factory Receipt.fromMap(dynamic map) {
    final m = Map<String, dynamic>.from(map as Map);
    return Receipt(
      filename: (m['filename'] ?? '').toString(),
      receiptType: (m['receiptType'] ?? '').toString(),
      amount: (m['amount'] ?? '').toString(),
      date: (m['date'] ?? '').toString(),
      otherInfo: (m['otherInfo'] ?? '').toString(),
    );
  }
}
