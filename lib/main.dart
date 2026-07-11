/*
  MyExpenseTrail
  Budget-focused expense tracker with weekly/monthly budget option
  and 15-day free trial.
*/

import 'dart:convert';
import 'dart:io';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:flutter/services.dart';
import 'package:csv/csv.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:open_file/open_file.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

// Ensure these files exist in your project
import 'legal_links.dart';
import 'pro_limits.dart';
import 'purchase_service.dart';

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
      debugShowCheckedModeBanner: false,
      theme: ThemeData(primarySwatch: Colors.teal, useMaterial3: true),
      home: const MyHomePage(title: 'MyExpenseTrail'),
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
  bool _isProUser = false;
  bool _devMode = false;

  static const int freeTrialDays = 15;
  static const String _trialStartDateKey = 'trialStartDate';
  static const String _budgetKey = 'budgetAmount';
  static const String _budgetPeriodKey = 'budgetPeriod';
  static const String _currencyKey = 'currency';
  static const String _receiptsKey = 'receipts';

  DateTime? _trialStartDate;
  bool _trialExpired = false;
  int _trialDaysLeft = freeTrialDays;

  final TextEditingController _budgetController = TextEditingController();
  final ImagePicker _picker = ImagePicker();

  final TextRecognizer _textRecognizer = TextRecognizer(
    script: TextRecognitionScript.latin,
  );

  final List<Receipt> _receipts = [];

  bool _isScanningStatement = false;

  String? _lastSavedImagePath;
  String _currency = '£';
  String _budgetPeriod = 'Monthly';
  final List<String> _currencies = ['£', '\$', '€', '¥', '₹', 'R'];

  @override
  void initState() {
    super.initState();
    _initApp();
  }

  Future<void> _initApp() async {
    await PurchaseService.instance.initialize();
    final isPro = await ProLimits.isPro();
    await _loadAllData();

    if (!mounted) return;
    setState(() => _isProUser = isPro);
  }

  Future<void> _loadAllData() async {
    final prefs = await SharedPreferences.getInstance();

    _budgetController.text = prefs.getString(_budgetKey) ?? '';
    _budgetPeriod = prefs.getString(_budgetPeriodKey) ?? 'Monthly';
    _currency = prefs.getString(_currencyKey) ?? '£';

    final trialStartStr = prefs.getString(_trialStartDateKey);

    if (trialStartStr == null) {
      _trialStartDate = DateTime.now();
      await prefs.setString(
        _trialStartDateKey,
        _trialStartDate!.toIso8601String(),
      );
    } else {
      _trialStartDate = DateTime.tryParse(trialStartStr) ?? DateTime.now();
    }

    final daysUsed = DateTime.now().difference(_trialStartDate!).inDays;
    _trialDaysLeft = (freeTrialDays - daysUsed).clamp(0, freeTrialDays);
    _trialExpired = daysUsed >= freeTrialDays;

    final dataStr = prefs.getString(_receiptsKey);
    if (dataStr != null) {
      final List<dynamic> list = jsonDecode(dataStr);
      _receipts
        ..clear()
        ..addAll(list.map((e) => Receipt.fromMap(e)));
    }
  }

  @override
  void dispose() {
    _budgetController.dispose();
    _textRecognizer.close();
    super.dispose();
  }

  bool get _hasAccess => _isProUser || !_trialExpired || _devMode;

  bool _checkAccess() {
    if (_hasAccess) return true;
    _showTrialExpiredDialog();
    return false;
  }

  double get _totalExpenses {
    double total = 0;
    for (final r in _receipts) {
      total += double.tryParse(r.amount) ?? 0;
    }
    return total;
  }

  double get _budgetAmount =>
      double.tryParse(_budgetController.text.trim()) ?? 0;

  double get _remainingBudget => _budgetAmount - _totalExpenses;

  Future<void> _saveBudget(String value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_budgetKey, value);
  }

  Future<void> _saveBudgetPeriod(String value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_budgetPeriodKey, value);
  }

  Future<void> _saveCurrency(String value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_currencyKey, value);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: GestureDetector(
          onLongPress: () {
            setState(() => _devMode = !_devMode);
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  _devMode
                      ? '🔓 DEV MODE ON - trial bypassed'
                      : '🔒 Dev Mode OFF - trial active',
                ),
                backgroundColor: _devMode ? Colors.green : Colors.red,
              ),
            );
          },
          child: Text(widget.title),
        ),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.upgrade),
            tooltip: 'Upgrade to Pro',
            onPressed: () => _showUpgrade(
              'You are currently in your 15-day free trial. You can subscribe anytime to keep Pro access after the trial ends.',
            ),
          ),
          DropdownButton<String>(
            value: _currency,
            dropdownColor: Colors.teal,
            iconEnabledColor: Colors.white,
            underline: const SizedBox(),
            items: _currencies
                .map(
                  (c) => DropdownMenuItem(
                    value: c,
                    child: Text(
                      c,
                      style: const TextStyle(color: Colors.white, fontSize: 18),
                    ),
                  ),
                )
                .toList(),
            onChanged: (value) async {
              if (value == null) return;
              setState(() => _currency = value);
              await _saveCurrency(value);
            },
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SingleChildScrollView(
        child: Column(
          children: [
            _trialBanner(),
            _budgetSummarySection(),
            _actionButtons(),
            const SizedBox(height: 16),
            _receiptSection(),
            const LegalLinks(), // Ensure legal_links.dart contains this widget
          ],
        ),
      ),
    );
  }

  Widget _trialBanner() {
    if (_isProUser) {
      return Container(
        width: double.infinity,
        color: Colors.green[50],
        padding: const EdgeInsets.all(12),
        child: const Text(
          '✅ Pro active — unlimited access',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.green, fontWeight: FontWeight.bold),
        ),
      );
    }

    return Container(
      width: double.infinity,
      color: _trialExpired ? Colors.red[50] : Colors.teal[50],
      padding: const EdgeInsets.all(12),
      child: Text(
        _trialExpired
            ? 'Your 15-day free trial has ended. Upgrade to continue.'
            : 'Free trial: $_trialDaysLeft day${_trialDaysLeft == 1 ? '' : 's'} left',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: _trialExpired ? Colors.red : Colors.teal,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _budgetSummarySection() {
    final budget = _budgetAmount;
    final spent = _totalExpenses;
    final remaining = _remainingBudget;
    final progress =
        budget <= 0 ? 0.0 : (spent / budget).clamp(0.0, 1.0).toDouble();

    return Container(
      color: Colors.grey[100],
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Take Control of Your Spending',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: Colors.teal,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Record expenses, track your budget, and see what you have left.',
            style: TextStyle(color: Colors.black54),
          ),
          const SizedBox(height: 20),
          const Text(
            'Budget Period',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: Colors.teal,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              ChoiceChip(
                label: const Text('Weekly'),
                selected: _budgetPeriod == 'Weekly',
                onSelected: (_) async {
                  setState(() => _budgetPeriod = 'Weekly');
                  await _saveBudgetPeriod('Weekly');
                },
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: const Text('Monthly'),
                selected: _budgetPeriod == 'Monthly',
                onSelected: (_) async {
                  setState(() => _budgetPeriod = 'Monthly');
                  await _saveBudgetPeriod('Monthly');
                },
              ),
            ],
          ),
          const SizedBox(height: 20),
          Text(
            '$_budgetPeriod Budget',
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: Colors.teal,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _budgetController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(
                RegExp(r'^\d*\.?\d{0,2}'),
              ),
            ],
            onChanged: (value) async {
              await _saveBudget(value);
              setState(() {});
            },
            decoration: InputDecoration(
              prefixText: '$_currency ',
              hintText: 'Enter your ${_budgetPeriod.toLowerCase()} budget...',
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _budgetFigure('Spent', spent),
              _budgetFigure('Remaining', remaining),
            ],
          ),
          const SizedBox(height: 12),
          LinearProgressIndicator(
            value: progress,
            minHeight: 10,
            borderRadius: BorderRadius.circular(20),
            backgroundColor: Colors.grey[300],
            color: remaining < 0 ? Colors.red : Colors.teal,
          ),
          const SizedBox(height: 10),
          Text(
            budget <= 0
                ? 'Set a ${_budgetPeriod.toLowerCase()} budget to start tracking.'
                : remaining < 0
                    ? 'You are over budget by $_currency${remaining.abs().toStringAsFixed(2)}'
                    : 'You have $_currency${remaining.toStringAsFixed(2)} left this ${_budgetPeriod.toLowerCase()}',
            style: TextStyle(
              color: remaining < 0 ? Colors.red : Colors.teal,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _budgetFigure(String label, double value) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: Colors.black54)),
          const SizedBox(height: 4),
          Text(
            '$_currency${value.toStringAsFixed(2)}',
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
        ],
      );

  Widget _actionButtons() => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Start Saving Money',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Colors.teal,
              ),
            ),
            const SizedBox(height: 16),
            _fullWidthBtn(
              Icons.add_circle_outline,
              'Add Expense',
              _captureAndSaveImage,
              Colors.teal,
            ),
            _fullWidthBtn(
              Icons.document_scanner_outlined,
              _isScanningStatement
                  ? 'Scanning Bank Screenshot...'
                  : 'Scan Bank Screenshot',
              _scanBankScreenshot,
              Colors.indigo,
            ),
            _fullWidthBtn(
              Icons.file_download,
              'Export Expense CSV',
              _exportReceiptCsv,
              Colors.blue,
            ),
            _fullWidthBtn(
              Icons.image,
              'Open Last Receipt Image',
              _openLastImage,
              Colors.grey,
            ),
            const SizedBox(height: 12),
            _fullWidthBtn(
              Icons.picture_as_pdf,
              'Export Budget Report',
              _generatePdfReport,
              Colors.teal.shade700,
            ),
          ],
        ),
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
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ),
      );

  Widget _receiptSection() => _genericListSection(
        title: 'Recent Expenses',
        count: _receipts.length,
        emptyHint: 'Tap "Add Expense" to start tracking your spending!',
        child: ListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: _receipts.length,
          itemBuilder: (_, i) => _receiptTile(_receipts[i], i),
        ),
      );

  Widget _receiptTile(Receipt r, int idx) => Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: ListTile(
          leading: const Icon(Icons.receipt_long, color: Colors.teal),
          title: Text(
            r.receiptType,
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Amount: $_currency${r.amount}'),
              Text('Date: ${r.date}'),
              if (r.otherInfo.isNotEmpty)
                Text(
                  'Notes: ${r.otherInfo}',
                  style: const TextStyle(fontSize: 12),
                ),
              const SizedBox(height: 4),
              const Text(
                'Tap to edit',
                style: TextStyle(fontSize: 11, color: Colors.grey),
              ),
            ],
          ),
          onTap: () async {
            if (!_checkAccess()) return;

            final edited = await _showExpenseDialog(existing: r);
            if (edited == null) return;

            setState(() {
              _receipts[idx] = Receipt(
                filename: r.filename,
                receiptType: edited['receiptType']!,
                amount: edited['amount']!,
                date: edited['date']!,
                otherInfo: edited['otherInfo']!,
              );
            });

            await _saveReceipts();

            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Expense updated')),
            );
          },
          trailing: IconButton(
            icon: const Icon(Icons.delete, color: Colors.red),
            onPressed: () async {
              if (!_checkAccess()) return;
              setState(() => _receipts.removeAt(idx));
              await _saveReceipts();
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Colors.teal,
              ),
            ),
            Text('$count items', style: const TextStyle(color: Colors.grey)),
          ]),
          const SizedBox(height: 16),
          if (isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(40),
              decoration: BoxDecoration(
                color: Colors.grey[100],
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                children: [
                  Icon(Icons.savings, size: 64, color: Colors.grey[400]),
                  const SizedBox(height: 16),
                  Text(
                    emptyHint,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.grey),
                  ),
                ],
              ),
            )
          else
            child,
        ],
      ),
    );
  }

  Future<void> _scanBankScreenshot() async {
    if (!_checkAccess() || _isScanningStatement) return;

    try {
      final XFile? picked = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 100,
      );

      if (picked == null) return;

      setState(() => _isScanningStatement = true);

      final inputImage = InputImage.fromFilePath(picked.path);

      final recognizedText = await _textRecognizer.processImage(inputImage);

      if (!mounted) return;

      await showDialog<void>(
        context: context,
        builder: (dialogContext) {
          return AlertDialog(
            title: const Text('OCR Test Result'),
            content: SizedBox(
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: SelectableText(
                  recognizedText.text.trim().isEmpty
                      ? 'No text was detected.'
                      : recognizedText.text,
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Close'),
              ),
            ],
          );
        },
      );
    } catch (error, stackTrace) {
      debugPrint('OCR error: $error');
      debugPrintStack(stackTrace: stackTrace);

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not scan screenshot: $error'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isScanningStatement = false);
      }
    }
  }

  Future<void> _captureAndSaveImage() async {
    if (!_checkAccess()) return;

    try {
      final XFile? picked = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 85,
      );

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

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Expense saved: $_currency${rec.amount}')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e')),
      );
    }
  }

  Future<Map<String, String>?> _showExpenseDialog({Receipt? existing}) async {
    final now = DateTime.now();

    final type = TextEditingController(text: existing?.receiptType ?? '');
    final amt = TextEditingController(text: existing?.amount ?? '');

    final date = TextEditingController(
      text: existing?.date ??
          '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year}',
    );

    final notes = TextEditingController(text: existing?.otherInfo ?? '');

    return showDialog<Map<String, String>>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(existing == null ? 'Expense Details' : 'Edit Expense'),
        content: SingleChildScrollView(
          child: Column(
            children: [
              TextField(
                controller: type,
                decoration: const InputDecoration(labelText: 'Expense type'),
              ),
              TextField(
                controller: amt,
                decoration: const InputDecoration(labelText: 'Amount'),
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(
                    RegExp(r'^\d*\.?\d{0,2}'),
                  ),
                ],
              ),
              TextField(
                controller: date,
                decoration: const InputDecoration(labelText: 'Date'),
              ),
              TextField(
                controller: notes,
                decoration: const InputDecoration(labelText: 'Notes'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, {
              'receiptType': type.text.isEmpty ? 'Expense' : type.text,
              'amount': amt.text.isEmpty ? '0' : amt.text,
              'date': date.text,
              'otherInfo': notes.text,
            }),
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<void> _exportReceiptCsv() async {
    if (!_checkAccess()) return;

    try {
      final rows = <List<dynamic>>[
        ['File', 'Type', 'Amount', 'Date', 'Notes']
      ];

      for (var r in _receipts) {
        rows.add([r.filename, r.receiptType, r.amount, r.date, r.otherInfo]);
      }

      final csv = const ListToCsvConverter().convert(rows);
      final dir = await getApplicationDocumentsDirectory();
      final path = '${dir.path}/expense_receipts.csv';

      await File(path).writeAsString(csv);

      await Share.shareXFiles(
        [XFile(path)],
        subject: 'MyExpenseTrail CSV Export',
        text: 'Please find my expense CSV attached.',
        sharePositionOrigin: _shareOrigin(),
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Expense CSV exported')),
      );
    } catch (e) {
      debugPrint('CSV error: $e');
    }
  }

  Future<void> _generatePdfReport() async {
    if (!_checkAccess()) return;

    final pdf = pw.Document();
    final totalExpenses = _totalExpenses;
    final remaining = _remainingBudget;

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (pw.Context context) {
          return [
            pw.Header(
              level: 0,
              child: pw.Text(
                'MyExpenseTrail $_budgetPeriod Budget Report',
                style:
                    pw.TextStyle(fontSize: 24, fontWeight: pw.FontWeight.bold),
              ),
            ),
            pw.SizedBox(height: 8),
            pw.Text('Generated: ${DateTime.now().toString().split('.')[0]}'),
            pw.SizedBox(height: 20),
            pw.Text(
              '$_budgetPeriod Budget: $_currency${_budgetAmount.toStringAsFixed(2)}',
            ),
            pw.Text(
              'Total Spend: $_currency${totalExpenses.toStringAsFixed(2)}',
            ),
            pw.Text(
              'Remaining: $_currency${remaining.toStringAsFixed(2)}',
            ),
            pw.SizedBox(height: 20),
            pw.Header(
              level: 1,
              child: pw.Text('Expenses (${_receipts.length} entries)'),
            ),
            if (_receipts.isEmpty)
              pw.Text('No expenses recorded.')
            else
              pw.Table.fromTextArray(
                headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                headers: ['Date', 'Type', 'Amount', 'Notes'],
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
        'MyExpenseTrail_Report_${DateTime.now().millisecondsSinceEpoch}.pdf';
    final filepath = '${dir.path}/$filename';

    await File(filepath).writeAsBytes(await pdf.save());

    await Share.shareXFiles(
      [XFile(filepath)],
      subject: 'MyExpenseTrail Budget Report',
      text: 'Please find my budget report attached.',
      sharePositionOrigin: _shareOrigin(),
    );

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Budget report generated')),
    );
  }

  void _showTrialExpiredDialog() {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Free trial ended'),
        content: const Text('Your 15-day free trial has ended.\n\n'
            'Continue using MyExpenseTrail for £2.99/month or the local equivalent shown by your App Store unless cancelled.\n\n'
            'Your subscription renews automatically until cancelled. You can cancel anytime from your App Store subscription settings.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Not now'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(context);
              _showUpgrade(
                'Your 15-day free trial has ended. Continue for £2.99/month or the local equivalent shown by your App Store unless cancelled.',
              );
            },
            child: const Text('Upgrade to Pro'),
          ),
        ],
      ),
    );
  }

  void _showUpgrade(String msg) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Start your 15-day free trial'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(msg),
              const SizedBox(height: 16),
              const Text(
                '15 days free. Then £2.99/month or the local equivalent shown by your App Store unless cancelled.',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              const Text(
                'Includes:\n'
                '• Unlimited expense tracking\n'
                '• Unlimited budgets\n'
                '• Unlimited receipt storage\n'
                '• Unlimited CSV exports\n'
                '• Unlimited PDF reports',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 8),
              const Text(
                'Your 15-day free trial begins immediately after subscribing.\n\n'
                'Unless cancelled at least 24 hours before the end of the trial, your subscription automatically renews at £2.99/month or the local equivalent.\n\n'
                'Payment will be charged to your App Store account after the free trial ends.\n\n'
                'You can manage or cancel your subscription anytime in your App Store subscription settings.',
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
              TextButton(
                onPressed: () {
                  const termsUrl = 'https://myexpensetrail.com/terms';
                  launchUrl(Uri.parse(termsUrl));
                },
                child: const Text('Terms of Use'),
              ),
              TextButton(
                onPressed: () {
                  const privacyUrl = 'https://myexpensetrail.com/privacy';
                  launchUrl(Uri.parse(privacyUrl));
                },
                child: const Text('Privacy Policy'),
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
              final isPro = await ProLimits.isPro();
              if (!mounted) return;
              setState(() => _isProUser = isPro);
            },
            child: const Text('Restore'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(context);

              bool success = false;
              try {
                // success = await PurchaseService.instance.purchase();
                success = false;
              } catch (e) {
                debugPrint('Purchase error: $e');
              }

              if (!mounted) return;
              final isPro = await ProLimits.isPro();

              setState(() => _isProUser = isPro);

              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    success || isPro
                        ? 'Pro activated'
                        : 'Purchase was not completed',
                  ),
                ),
              );
            },
            child: const Text('Subscribe'),
          ),
        ],
      ),
    );
  }

  Rect _shareOrigin() {
    final box = context.findRenderObject() as RenderBox;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  Future<void> _openLastImage() async {
    if (!_checkAccess()) return;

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
    await prefs.setString(_receiptsKey, jsonEncode(list));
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
