import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  runApp(const CalculatorApp());
}

class CalculatorApp extends StatelessWidget {
  const CalculatorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Calculator with Firestore',
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
      ),
      home: const AuthGate(),
    );
  }
}

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  late final Future<User?> _authFuture;

  @override
  void initState() {
    super.initState();
    _authFuture = _signInAnonymously();
  }

  Future<User?> _signInAnonymously() async {
    final auth = FirebaseAuth.instance;

    if (auth.currentUser != null) {
      return auth.currentUser;
    }

    final credential = await auth.signInAnonymously();
    return credential.user;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<User?>(
      future: _authFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            backgroundColor: Color(0xFF0B0B0F),
            body: Center(
              child: CircularProgressIndicator(),
            ),
          );
        }

        if (snapshot.hasError || snapshot.data == null) {
          return Scaffold(
            backgroundColor: const Color(0xFF0B0B0F),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Firebase Auth error.\n\n'
                      'Проверь, что в Firebase Console включён Anonymous sign-in.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 18),
                ),
              ),
            ),
          );
        }

        return const CalculatorScreen();
      },
    );
  }
}

class CalculatorScreen extends StatefulWidget {
  const CalculatorScreen({super.key});

  @override
  State<CalculatorScreen> createState() => _CalculatorScreenState();
}

class _CalculatorScreenState extends State<CalculatorScreen> {
  String _input = '0';
  String _expression = '';
  double? _firstNumber;
  String? _operator;
  bool _shouldResetInput = false;
  bool _saving = false;

  User get _user => FirebaseAuth.instance.currentUser!;

  CollectionReference<Map<String, dynamic>> get _historyCollection {
    return FirebaseFirestore.instance
        .collection('users')
        .doc(_user.uid)
        .collection('history');
  }

  void _onButtonPressed(String label) {
    if (label == 'AC') {
      _clear();
    } else if (label == '+/-') {
      _toggleSign();
    } else if (label == '%') {
      _percent();
    } else if (_isOperator(label)) {
      _setOperator(label);
    } else if (label == '=') {
      _calculateAndSave();
    } else {
      _inputValue(label);
    }
  }

  bool _isOperator(String value) {
    return value == '+' || value == '−' || value == '×' || value == '÷';
  }

  void _clear() {
    setState(() {
      _input = '0';
      _expression = '';
      _firstNumber = null;
      _operator = null;
      _shouldResetInput = false;
    });
  }

  void _inputValue(String value) {
    setState(() {
      if (_input == 'Error') {
        _input = '0';
        _expression = '';
      }

      if (_shouldResetInput) {
        _input = value == '.' ? '0.' : value;
        _shouldResetInput = false;
        return;
      }

      if (value == '.') {
        if (!_input.contains('.')) {
          _input += '.';
        }
        return;
      }

      if (_input == '0') {
        _input = value;
      } else {
        _input += value;
      }
    });
  }

  void _toggleSign() {
    setState(() {
      if (_input == '0' || _input == 'Error') return;

      if (_input.startsWith('-')) {
        _input = _input.substring(1);
      } else {
        _input = '-$_input';
      }
    });
  }

  void _percent() {
    final value = double.tryParse(_input);
    if (value == null) return;

    setState(() {
      _input = _formatNumber(value / 100);
    });
  }

  void _setOperator(String operator) {
    final currentValue = double.tryParse(_input);
    if (currentValue == null) return;

    setState(() {
      if (_firstNumber != null && _operator != null && !_shouldResetInput) {
        final result = _calculateResult(
          _firstNumber!,
          currentValue,
          _operator!,
        );

        if (result == null) {
          _input = 'Error';
          _expression = '';
          _firstNumber = null;
          _operator = null;
          _shouldResetInput = true;
          return;
        }

        _firstNumber = result;
        _input = _formatNumber(result);
      } else {
        _firstNumber = currentValue;
      }

      _operator = operator;
      _expression = '${_formatNumber(_firstNumber!)} $operator';
      _shouldResetInput = true;
    });
  }

  Future<void> _calculateAndSave() async {
    if (_firstNumber == null || _operator == null || _shouldResetInput) {
      return;
    }

    final secondNumber = double.tryParse(_input);
    if (secondNumber == null) return;

    final result = _calculateResult(
      _firstNumber!,
      secondNumber,
      _operator!,
    );

    final expressionText =
        '${_formatNumber(_firstNumber!)} $_operator ${_formatNumber(secondNumber)}';

    if (result == null) {
      setState(() {
        _input = 'Error';
        _expression = expressionText;
        _firstNumber = null;
        _operator = null;
        _shouldResetInput = true;
      });
      return;
    }

    final resultText = _formatNumber(result);

    setState(() {
      _input = resultText;
      _expression = expressionText;
      _firstNumber = null;
      _operator = null;
      _shouldResetInput = true;
    });

    await _saveHistory(expressionText, resultText);
  }

  double? _calculateResult(double first, double second, String operator) {
    switch (operator) {
      case '+':
        return first + second;
      case '−':
        return first - second;
      case '×':
        return first * second;
      case '÷':
        if (second == 0) return null;
        return first / second;
      default:
        return null;
    }
  }

  Future<void> _saveHistory(String expression, String result) async {
    try {
      setState(() {
        _saving = true;
      });

      await _historyCollection.add({
        'expression': expression,
        'result': result,
        'createdAt': FieldValue.serverTimestamp(),
        'createdAtClient': Timestamp.now(),
        'authorId': _user.uid,
      });
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Не удалось сохранить историю: $e'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
        });
      }
    }
  }

  String _formatNumber(double value) {
    if (value.isInfinite || value.isNaN) {
      return 'Error';
    }

    if (value == value.roundToDouble()) {
      return value.toInt().toString();
    }

    return value
        .toStringAsFixed(8)
        .replaceAll(RegExp(r'0+$'), '')
        .replaceAll(RegExp(r'\.$'), '');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0B0B0F),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0B0B0F),
        title: const Text('Calculator'),
        actions: [
          IconButton(
            tooltip: 'History',
            icon: const Icon(Icons.history),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const HistoryScreen(),
                ),
              );
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              flex: 3,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 16,
                ),
                alignment: Alignment.bottomRight,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      _saving ? 'Saving to Firestore...' : _expression,
                      style: const TextStyle(
                        fontSize: 24,
                        color: Colors.white54,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _input,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 56,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              flex: 7,
              child: Container(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    _row([
                      _button('AC', type: BtnType.function),
                      _button('+/-', type: BtnType.function),
                      _button('%', type: BtnType.function),
                      _button('÷', type: BtnType.op),
                    ]),
                    _row([
                      _button('7'),
                      _button('8'),
                      _button('9'),
                      _button('×', type: BtnType.op),
                    ]),
                    _row([
                      _button('4'),
                      _button('5'),
                      _button('6'),
                      _button('−', type: BtnType.op),
                    ]),
                    _row([
                      _button('1'),
                      _button('2'),
                      _button('3'),
                      _button('+', type: BtnType.op),
                    ]),
                    _row([
                      _button('0', isWide: true),
                      _button('.'),
                      _button('=', type: BtnType.equals),
                    ]),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _button(
      String label, {
        BtnType type = BtnType.normal,
        bool isWide = false,
      }) {
    return CalcButton(
      label: label,
      type: type,
      isWide: isWide,
      onPressed: () => _onButtonPressed(label),
    );
  }

  static Widget _row(List<Widget> children) {
    return Expanded(
      child: Row(
        children: children
            .map(
              (w) => Expanded(
            flex: w is CalcButton && w.isWide ? 2 : 1,
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: w,
            ),
          ),
        )
            .toList(),
      ),
    );
  }
}

class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      return const Scaffold(
        backgroundColor: Color(0xFF0B0B0F),
        body: Center(
          child: Text('User is not signed in'),
        ),
      );
    }

    final historyQuery = FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .collection('history')
        .orderBy('createdAtClient', descending: true);

    return Scaffold(
      backgroundColor: const Color(0xFF0B0B0F),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0B0B0F),
        title: const Text('Calculation History'),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: historyQuery.snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Ошибка загрузки истории:\n${snapshot.error}',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }

          if (!snapshot.hasData) {
            return const Center(
              child: CircularProgressIndicator(),
            );
          }

          final docs = snapshot.data!.docs;

          if (docs.isEmpty) {
            return const Center(
              child: Text(
                'History is empty',
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 18,
                ),
              ),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: docs.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final data = docs[index].data();

              final expression = data['expression'] as String? ?? '';
              final result = data['result'] as String? ?? '';
              final timestamp =
                  data['createdAt'] as Timestamp? ??
                      data['createdAtClient'] as Timestamp?;

              final dateText = timestamp == null
                  ? 'No date'
                  : DateFormat('dd.MM.yyyy HH:mm').format(timestamp.toDate());

              return Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFF14141B),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      expression,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 18,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '= $result',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 26,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      dateText,
                      style: const TextStyle(
                        color: Colors.white38,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

enum BtnType { normal, op, function, equals }

class CalcButton extends StatelessWidget {
  final String label;
  final BtnType type;
  final bool isWide;
  final VoidCallback onPressed;

  const CalcButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.type = BtnType.normal,
    this.isWide = false,
  });

  @override
  Widget build(BuildContext context) {
    final Color bg;
    final Color fg;

    switch (type) {
      case BtnType.op:
        bg = const Color(0xFF2A2A35);
        fg = Colors.white;
        break;
      case BtnType.function:
        bg = const Color(0xFF1E1E26);
        fg = Colors.white70;
        break;
      case BtnType.equals:
        bg = const Color(0xFFFFB020);
        fg = Colors.black;
        break;
      case BtnType.normal:
        bg = const Color(0xFF14141B);
        fg = Colors.white;
        break;
    }

    return ElevatedButton(
      onPressed: onPressed,
      style: ElevatedButton.styleFrom(
        backgroundColor: bg,
        foregroundColor: fg,
        elevation: 0,
        padding: const EdgeInsets.symmetric(vertical: 18),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
        ),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}