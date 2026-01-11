// main.dart – MyTaxTrail with Expense + Income
// pubspec.yaml must contain same packages as before plus path_provider, etc.

import 'dart:io';
import 'dart:convert';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:open_file/open_file.dart';
import 'package:csv/csv.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MyApp());
}

/*────────────────────────── App Shell ──────────────────────────*/
class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'MyTaxTrail',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(primarySwatch: Colors.teal, useMaterial3: true),
        home: const MyHomePage(title: 'Welcome to MyTaxTrail'),
      );
}

/*────────────────────────── Models ─────────────────────────────*/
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

  Map<String, dynamic> toMap() => {
        'filename': filename,
        'receiptType': receiptType,
        'amount': amount,
        'date': date,
        'otherInfo': otherInfo,
        'taxReference': taxReference,
      };

  factory Receipt.fromMap(Map<String, dynamic> m) => Receipt(
        filename: m['filename'] ?? '',
        receiptType: m['receiptType'] ?? '',
        amount: m['amount'] ?? '',
        date: m['date'] ?? '',
        otherInfo: m['otherInfo'] ?? '',
        taxReference: m['taxReference'] ?? '',
      );
}

/// New model dedicated to Income entries (no image path needed)
class IncomeEntry {
  final String source;
  final String amount;
  final String date;
  final String notes;
  final String taxReference;

  IncomeEntry({
    required this.source,
    required this.amount,
    required this.date,
    required this.notes,
    this.taxReference = '',
  });

  Map<String, dynamic> toMap() => {
        'source': source,
        'amount': amount,
        'date': date,
        'notes': notes,
        'taxReference': taxReference,
      };

  factory IncomeEntry.fromMap(Map<String, dynamic> m) => IncomeEntry(
        source: m['source'] ?? '',
        amount: m['amount'] ?? '',
        date: m['date'] ?? '',
        notes: m['notes'] ?? '',
        taxReference: m['taxReference'] ?? '',
      );
}

/*───────────────────────── Home State ──────────────────────────*/
class MyHomePage extends StatefulWidget {
  const MyHomePage({super.key, required this.title});
  final String title;

  @override
  State<MyHomePage> createState() => _MyHomePageState();
}

class _MyHomePageState extends State<MyHomePage> {
  /* ---------- EXISTING RECEIPT STATE ---------- */

  DateTime? _lastPdfDate;
  static const String _lastPdfDateKey = 'lastPdfDate';
  bool _devMode = false; // Long-press title to toggle
  String _currency = '£'; // Default currency
  final List<String> _currencies = ['£', '\$', '€', '¥', '₹', 'R'];

  final ImagePicker _picker = ImagePicker();
  final List<Receipt> _receipts = [];
  String? _lastSavedImagePath;

  /* ---------- NEW: INCOME STATE --------------- */
  final List<IncomeEntry> _incomes = [];

  /* ---------- Common State ---------- */
  final TextEditingController _taxRefController = TextEditingController();

  static const _receiptsKey = 'receipts_list';
  static const _incomesKey = 'income_list';
  static const _taxRefKey = 'tax_reference';
  static const String _currencyKey = 'currency';

  @override
  void initState() {
    super.initState();
    _loadAllData();

    // Show limits info when app opens
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _showFreeLimitsInfo();
    });
  }

  @override
  void dispose() {
    _taxRefController.dispose();
    super.dispose();
  }

  int _entriesThisMonth() {
    final now = DateTime.now();
    final receiptCount = _receipts.where((r) {
      final date = DateTime.tryParse(r.date);
      return date != null && date.year == now.year && date.month == now.month;
    }).length;
    final incomeCount = _incomes.where((i) {
      final date = DateTime.tryParse(i.date);
      return date != null && date.year == now.year && date.month == now.month;
    }).length;
    return receiptCount + incomeCount;
  }

  bool _canAddEntry() {
    return _entriesThisMonth() < 10;
  }

  void _showUpgradeDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Upgrade to Pro'),
        content: const Text(
          'You have reached the limit of 10 entries this month.\n\n'
          'Upgrade to Pro for unlimited entries!',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Pro upgrade coming soon!')),
              );
            },
            child: const Text('Upgrade'),
          ),
        ],
      ),
    );
  }

  void _showFreeLimitsInfo() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Free Version Limits'),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.receipt_long, color: Colors.orange),
                SizedBox(width: 8),
                Expanded(child: Text('10 entries per month')),
              ],
            ),
            SizedBox(height: 12),
            Row(
              children: [
                Icon(Icons.picture_as_pdf, color: Colors.red),
                SizedBox(width: 8),
                Expanded(child: Text('1 PDF report every 3 months')),
              ],
            ),
            SizedBox(height: 16),
            Text(
              'Upgrade to Pro for unlimited entries and PDF reports!',
              style: TextStyle(fontStyle: FontStyle.italic, color: Colors.grey),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Pro upgrade coming soon!')),
              );
            },
            child: const Text('Upgrade to Pro'),
          ),
        ],
      ),
    );
  }

  bool _canGeneratePdf() {
    if (_lastPdfDate == null) return true;

    final now = DateTime.now();
    final monthsSinceLastPdf = (now.year - _lastPdfDate!.year) * 12 +
        (now.month - _lastPdfDate!.month);

    return monthsSinceLastPdf >= 3;
  }

  void _showPdfLimitDialog() {
    final nextAvailable =
        DateTime(_lastPdfDate!.year, _lastPdfDate!.month + 3, 1);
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
          'Free version allows 1 PDF report every 3 months.\n\n'
          'Your next PDF will be available in $monthName ${nextAvailable.year}.\n\n'
          'Upgrade to Pro for unlimited PDF reports!',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Pro upgrade coming soon!')),
              );
            },
            child: const Text('Upgrade to Pro'),
          ),
        ],
      ),
    );
  }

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

    double totalIncome = 0;
    for (final i in _incomes) {
      totalIncome += double.tryParse(i.amount) ?? 0;
    }

    final netProfit = totalIncome - totalExpenses;

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (pw.Context context) {
          return [
            pw.Header(
              level: 0,
              child: pw.Text(
                'TaxTrail Financial Report',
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
                      'Total Income: $_currency${totalIncome.toStringAsFixed(2)}'),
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
              pw.Table.fromTextArray(
                headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                headers: ['Date', 'Type', 'Amount', 'Info'],
                data: _receipts
                    .map((r) => [
                          r.date,
                          r.receiptType,
                          '$_currency${r.amount}',
                        ])
                    .toList(),
              ),
            pw.SizedBox(height: 20),
            pw.Header(
                level: 1,
                child: pw.Text('Income (${_incomes.length} entries)')),
            if (_incomes.isEmpty)
              pw.Text('No income recorded.')
            else
              pw.Table.fromTextArray(
                headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                headers: ['Date', 'Source', 'Amount', 'Notes'],
                data: _incomes
                    .map((i) => [
                          i.date,
                          i.source,
                          '$_currency${i.amount}',
                          i.notes,
                        ])
                    .toList(),
              ),
          ];
        },
      ),
    );

    _lastPdfDate = DateTime.now();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_lastPdfDateKey, _lastPdfDate!.toIso8601String());

    await Printing.layoutPdf(
      onLayout: (PdfPageFormat format) async => pdf.save(),
      name:
          'TaxTrail_Report_$_currency {DateTime.now().millisecondsSinceEpoch}.pdf',
    );
  }

  /*────────────────────── Data load/save ─────────────────────*/
  Future<void> _loadAllData() async {
    await Future.wait([_loadTaxReference(), _loadReceipts(), _loadIncome()]);

    // Load last PDF date
    final prefs = await SharedPreferences.getInstance();
    final lastPdfStr = prefs.getString(_lastPdfDateKey);
    if (lastPdfStr != null) {
      _lastPdfDate = DateTime.tryParse(lastPdfStr);
    }

    // Load currency preference
    final savedCurrency = prefs.getString(_currencyKey);
    if (savedCurrency != null) {
      _currency = savedCurrency;
    }
  }

  void _toggleDevMode() {
    setState(() {
      _devMode = !_devMode;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(_devMode
            ? '🔓 Dev Mode ON - No limits'
            : '🔒 Dev Mode OFF - Limits active'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _saveCurrency(String currency) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_currencyKey, currency);
    setState(() {
      _currency = currency;
    });
  }

  Future<void> _loadTaxReference() async {
    final prefs = await SharedPreferences.getInstance();
    _taxRefController.text = prefs.getString(_taxRefKey) ?? '';
  }

  void _saveTaxReference(String v) async =>
      (await SharedPreferences.getInstance()).setString(_taxRefKey, v);

  /// Load receipts from SharedPreferences and update _lastSavedImagePath
  Future<void> _loadReceipts() async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_receiptsKey) ?? [];

    // Build a temporary list first (can use await inside this method)
    final tmpReceipts =
        list.map((e) => Receipt.fromMap(jsonDecode(e))).toList();

    // Figure out which saved receipt image is the most recent one
    String? latestImagePath;
    if (tmpReceipts.isNotEmpty) {
      final dir = await getApplicationDocumentsDirectory();

      // Scan from newest to oldest until we find a file that still exists
      for (final r in tmpReceipts.reversed) {
        final p = '${dir.path}/${r.filename}';
        if (File(p).existsSync()) {
          latestImagePath = p;
          break;
        }
      }
    }

    // Now update state – NO `await` inside setState
    setState(() {
      _receipts
        ..clear()
        ..addAll(tmpReceipts);
      _lastSavedImagePath = latestImagePath;
    });
  }

  Future<void> _saveReceipts() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
        _receiptsKey, _receipts.map((r) => jsonEncode(r.toMap())).toList());
  }

  /* Income persistence */
  Future<void> _loadIncome() async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_incomesKey) ?? [];
    setState(() {
      _incomes
        ..clear()
        ..addAll(list.map((e) => IncomeEntry.fromMap(jsonDecode(e))));
    });
  }

  Future<void> _saveIncome() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
        _incomesKey, _incomes.map((i) => jsonEncode(i.toMap())).toList());
  }

  /*────────────────────── Helpers ─────────────────────*/
  Rect _shareOrigin() {
    final box = context.findRenderObject() as RenderBox;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  /*────────────────────── EXPENSE FLOW (unchanged) ─────────────────────*/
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
        taxReference: _taxRefController.text,
      );

      setState(() {
        _receipts.add(rec);
        _lastSavedImagePath = savedPath;
      });

      await _saveReceipts();
      await _exportReceiptCsv();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Saved: $_currency fileName')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Error: $_currency e')));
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
              keyboardType: TextInputType.number,
            ),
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

  /*────────────────────── INCOME FLOW (new) ─────────────────────*/
  Future<void> _addIncome() async {
    final data = await _showIncomeDialog();
    if (data == null) return;

    final entry = IncomeEntry(
      source: data['source']!,
      amount: data['amount']!,
      date: data['date']!,
      notes: data['notes']!,
      taxReference: _taxRefController.text,
    );
    setState(() => _incomes.add(entry));
    await _saveIncome();
    await _exportIncomeCsv();

    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Income saved')));
  }

  Future<Map<String, String>?> _showIncomeDialog() async {
    final src = TextEditingController();
    final amt = TextEditingController();
    final date =
        TextEditingController(text: DateTime.now().toString().split(' ')[0]);
    final notes = TextEditingController();

    return showDialog<Map<String, String>>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Income Details'),
        content: SingleChildScrollView(
          child: Column(children: [
            TextField(
                controller: src,
                decoration: const InputDecoration(labelText: 'Source')),
            TextField(
              controller: amt,
              decoration: const InputDecoration(labelText: 'Amount'),
              keyboardType: TextInputType.number,
            ),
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
              'source': src.text.isEmpty ? 'Income' : src.text,
              'amount': amt.text,
              'date': date.text,
              'notes': notes.text,
            }),
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  /*────────────────────── CSV Export ─────────────────────*/
  Future<void> _exportReceiptCsv() async {
    try {
      final rows = <List<dynamic>>[
        ['Tax Ref', 'File', 'Type', 'Amount', 'Date', 'Notes']
      ];
      for (var r in _receipts) {
        rows.add([
          r.taxReference,
          r.filename,
          r.receiptType,
          r.amount,
          r.date,
          r.otherInfo
        ]);
      }
      final csv = const ListToCsvConverter().convert(rows);
      final dir = await getApplicationDocumentsDirectory();
      await File('${dir.path}/taxtrail_receipts.csv').writeAsString(csv);
    } catch (e) {
      print('CSV error: $e');
    }
  }

  Future<void> _exportIncomeCsv() async {
    try {
      final rows = <List<dynamic>>[
        ['Tax Ref', 'Source', 'Amount', 'Date', 'Notes']
      ];
      for (var i in _incomes) {
        rows.add([i.taxReference, i.source, i.amount, i.date, i.notes]);
      }
      final csv = const ListToCsvConverter().convert(rows);
      final dir = await getApplicationDocumentsDirectory();
      await File('$_currency {dir.path}/taxtrail_income.csv')
          .writeAsString(csv);
    } catch (e) {
      print('CSV error: $_currency e');
    }
  }

  Future<void> _openLastImage() async {
    if (_lastSavedImagePath != null) {
      await OpenFile.open(_lastSavedImagePath!);
    } else {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No image to open yet')),
      );
    }
  }

  /*────────────────────── Sharing helpers ─────────────────────*/
  Future<void> _shareCSV(String which) async {
    final dir = await getApplicationDocumentsDirectory();
    final path = '${dir.path}/$which';
    if (await File(path).exists()) {
      await Share.shareXFiles([XFile(path)],
          sharePositionOrigin: _shareOrigin());
    } else {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('File not found')));
    }
  }

  /*────────────────────── UI ─────────────────────*/
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: GestureDetector(
          onLongPress: _toggleDevMode,
          child: Text(widget.title),
        ),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
        actions: [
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
              if (value != null) _saveCurrency(value);
            },
          ),
          const SizedBox(width: 8),
        ],
      ), // AppBar
      body: SingleChildScrollView(
        child: Column(
          children: [
            _taxReferenceSection(),
            _actionButtons(),
            const SizedBox(height: 16),
            _receiptSection(),
            const SizedBox(height: 16),
            _incomeSection(),
            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }

  /* ---- Sub-widgets ---- */
  Widget _taxReferenceSection() => Container(
        color: Colors.grey[100],
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Tax Reference',
              style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Colors.teal)),
          const SizedBox(height: 12),
          TextField(
            controller: _taxRefController,
            decoration: InputDecoration(
              hintText: 'Enter your tax reference...',
              filled: true,
              fillColor: Colors.white,
              border:
                  OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            ),
            onChanged: _saveTaxReference,
          ),
        ]),
      );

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
          _fullWidthBtn(Icons.add, 'Record Income', _addIncome, Colors.green),
          const SizedBox(height: 12),
          _fullWidthBtn(Icons.share, 'Share Receipt CSV',
              () => _shareCSV('taxtrail_receipts.csv'), Colors.blue),
          _fullWidthBtn(Icons.share, 'Share Income CSV',
              () => _shareCSV('taxtrail_income.csv'), Colors.indigo),
          const SizedBox(height: 12),
          _fullWidthBtn(
              Icons.image,
              'Open Last Receipt Image',
              _openLastImage, // ← function reference (no quotes)
              Colors.orange),
          const SizedBox(height: 12),
          _fullWidthBtn(
            Icons.picture_as_pdf,
            'Generate PDF Report',
            _generatePdfReport,
            Colors.black,
          ),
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

  Widget _incomeSection() => _genericListSection(
        title: 'Your Income',
        count: _incomes.length,
        emptyHint: 'Tap "Record Income" to add one!',
        child: ListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: _incomes.length,
          itemBuilder: (_, i) => _incomeTile(_incomes[i], i),
        ),
      );

  Widget _incomeTile(IncomeEntry e, int idx) => Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: ListTile(
          leading: const Icon(Icons.attach_money, color: Colors.green),
          title: Text(e.source,
              style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Amount: $_currency {e.amount}'),
            Text('Date: $_currency {e.date}',
                style: const TextStyle(fontSize: 12)),
            if (e.notes.isNotEmpty)
              Text('Notes: $_currency {e.notes}',
                  style: const TextStyle(fontSize: 12)),
          ]),
          trailing: IconButton(
            icon: const Icon(Icons.delete, color: Colors.red),
            onPressed: () async {
              setState(() => _incomes.removeAt(idx));
              await _saveIncome();
              await _exportIncomeCsv();
            },
          ),
        ),
      );

  Widget _genericListSection({
    required String title,
    required int count,
    required Widget child,
    required String emptyHint,
  }) {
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
}
