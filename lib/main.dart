import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:flutter_tts/flutter_tts.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:http/http.dart' as http;
import 'package:lottie/lottie.dart';
import 'dart:convert';

// PASTE YOUR OWN GEMINI API KEY BELOW, between the quotes
const String geminiApiKey = "PASTE_YOUR_OWN_GEMINI_API_KEY_HERE";

void main() {
  runApp(const Spidersetu());
}

class Spidersetu extends StatelessWidget {
 const Spidersetu({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Spidersetu',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFFE0263C),
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0D0D0D),
        fontFamily: 'Roboto',
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF1A1A1A),
          foregroundColor: Colors.white,
          elevation: 0,
          centerTitle: false,
        ),
      ),
      home: const ChatScreen(),
    );
  }
}

class AppLanguage {
  final String label;
  final String speechLocale;
  final String ttsLocale;
  const AppLanguage(this.label, this.speechLocale, this.ttsLocale);
}

const List<AppLanguage> supportedLanguages = [
  AppLanguage("English", "en_IN", "en-IN"),
  AppLanguage("हिन्दी (Hindi)", "hi_IN", "hi-IN"),
  AppLanguage("தமிழ் (Tamil)", "ta_IN", "ta-IN"),
  AppLanguage("తెలుగు (Telugu)", "te_IN", "te-IN"),
  AppLanguage("मराठी (Marathi)", "mr_IN", "mr-IN"),
  AppLanguage("বাংলা (Bengali)", "bn_IN", "bn-IN"),
  AppLanguage("ગુજરાતી (Gujarati)", "gu_IN", "gu-IN"),
  AppLanguage("ಕನ್ನಡ (Kannada)", "kn_IN", "kn-IN"),
];

class ChatMessage {
  final String question;
  final String answer;
  ChatMessage(this.question, this.answer);
}

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with TickerProviderStateMixin {
  final stt.SpeechToText _speech = stt.SpeechToText();
  final FlutterTts _tts = FlutterTts();
  final TextEditingController _textController = TextEditingController();

  bool _isListening = false;
  bool _isThinking = false;
  String _userText = "";
  String _aiText = "";

  AppLanguage _selectedLanguage = supportedLanguages[0];
  final List<ChatMessage> _history = [];

  List<List<ChatMessage>> _pastSessions = [];

  late AnimationController _pulseController;

  bool _showGreetingBubble = true;

  @override
  void initState() {
    super.initState();
    _requestPermissions();

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );

    Future.delayed(const Duration(seconds: 4), () {
      if (mounted) setState(() => _showGreetingBubble = false);
    });
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _textController.dispose();
    super.dispose();
  }

  Future<void> _requestPermissions() async {
    await Permission.microphone.request();
  }

  void _startListening() async {
    bool available = await _speech.initialize();
    if (available) {
      setState(() {
        _isListening = true;
        _userText = "";
        _aiText = "";
      });
      _pulseController.repeat();
      _speech.listen(
        localeId: _selectedLanguage.speechLocale,
        onResult: (result) {
          setState(() {
            _userText = result.recognizedWords;
          });
        },
      );
    }
  }

  void _stopListening() async {
    _speech.stop();
    _pulseController.stop();
    _pulseController.reset();
    setState(() => _isListening = false);

    if (_userText.trim().isNotEmpty) {
      await _askGemini(_userText);
    }
  }

  void _sendTypedMessage() async {
    final text = _textController.text.trim();
    if (text.isEmpty) return;
    _textController.clear();
    await _askGemini(text);
  }

  bool _needsLiveSearch(String question) {
    final q = question.toLowerCase();
    const triggers = [
      'weather', 'temperature', 'rain', 'forecast',
      'news', 'headline', 'latest',
      'score', 'match', 'result', 'won', 'win',
      'price', 'stock', 'rate', 'exchange',
      'today', 'tonight', 'this week', 'right now', 'currently',
      'who is the current', 'who is the president', 'who is the prime minister',
      'election', 'live', 'update',
    ];
    return triggers.any((t) => q.contains(t));
  }

  // Builds the request body. useSearch controls whether the "tools"
  // (google_search) field is included.
  Map<String, dynamic> _buildRequestBody(String question, bool useSearch) {
    return {
      "system_instruction": {
        "parts": [
          {
            "text":
                "You are Spiderset, a helpful voice-first AI assistant built to help people in India who prefer speaking over typing. If anyone asks your name or who made you, say you are spidersetu. Keep answers concise and conversational since they will be spoken aloud. The current real date and time is ${DateTime.now().toString()}, use this to answer any date/day/time questions accurately. ${useSearch ? "You HAVE access to live internet search — use it whenever a question needs current information like weather, news, sports scores, prices, or recent events. Don't guess when you can search for the real answer." : "If the question needs live/current information you cannot verify, briefly say your best general knowledge answer while noting it may not be fully up to date."} IMPORTANT: Always reply in ${_selectedLanguage.label} language, regardless of what language the question was asked in."
          }
        ]
      },
      if (useSearch) "tools": [
        {"google_search": {}}
      ],
      "contents": [
        ..._history.expand((msg) => [
              {
                "role": "user",
                "parts": [{"text": msg.question}]
              },
              {
                "role": "model",
                "parts": [{"text": msg.answer}]
              },
            ]),
        {
          "role": "user",
          "parts": [
            {"text": question}
          ]
        }
      ]
    };
  }

  Future<void> _askGemini(String question) async {
    setState(() {
      _isThinking = true;
      _aiText = "";
    });

    final url = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/gemini-3.6-flash:generateContent?key=$geminiApiKey',
    );

    final wantsSearch = _needsLiveSearch(question);

    try {
      var response = await http.post(
        url,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(_buildRequestBody(question, wantsSearch)),
      );

      // If a grounded (search) request hits a quota/rate error, retry
      // once without search so the user still gets a best-effort answer
      // instead of a raw error.
      bool fellBackFromSearch = false;
      if (wantsSearch && response.statusCode == 429) {
        print("GEMINI 429 on grounded request — retrying without search.");
        response = await http.post(
          url,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(_buildRequestBody(question, false)),
        );
        fellBackFromSearch = true;
      }

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        String reply = data['candidates'][0]['content']['parts'][0]['text'];

        if (fellBackFromSearch) {
          reply =
              "$reply\n\n(Note: I couldn't access live search right now, so this may not be fully up to date.)";
        }

        setState(() {
          _isThinking = false;
          _history.add(ChatMessage(question, reply));
          _userText = '';
          _aiText = '';
        });

        await _tts.setLanguage(_selectedLanguage.ttsLocale);
        await _tts.speak(reply);
      } else {
        final errorMsg = "GEMINI ERROR ${response.statusCode}: ${response.body}";
        print(errorMsg);
        setState(() {
          _isThinking = false;
        });
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(errorMsg), duration: const Duration(seconds: 10)),
          );
        }
      }
    } catch (e) {
      final errorMsg = "GEMINI EXCEPTION: $e";
      print(errorMsg);
      setState(() {
        _isThinking = false;
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(errorMsg), duration: const Duration(seconds: 10)),
        );
      }
    }
  }

  void _startNewChat() {
    setState(() {
      if (_history.isNotEmpty) {
        _pastSessions.insert(0, List<ChatMessage>.from(_history));
        _history.clear();
      }
      _userText = '';
      _aiText = '';
    });
    Navigator.pop(context);
  }

  void _openSession(int sessionIndex) {
    setState(() {
      final session = _pastSessions.removeAt(sessionIndex);
      if (_history.isNotEmpty) {
        _pastSessions.insert(0, List<ChatMessage>.from(_history));
      }
      _history.clear();
      _history.addAll(session);
      _userText = '';
      _aiText = '';
    });
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      drawer: _buildHistoryDrawer(),
      appBar: AppBar(
        title: Row(
          children: const [
            Text(' 🕸', style: TextStyle(fontSize: 22)),
            SizedBox(width: 8),
            Text('Sidersetu'),
          ],
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
          child: Column(
            children: [
              Expanded(child: _buildConversationArea()),
              const SizedBox(height: 12),
              _buildTextInputRow(),
              const SizedBox(height: 12),
              _buildMicButton(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHistoryDrawer() {
    return Drawer(
      backgroundColor: const Color(0xFF0D0D0D),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Row(
                children: const [
                  Text(' 🕸 ', style: TextStyle(fontSize: 22)),
                  SizedBox(width: 8),
                  Text("History",
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: Colors.white)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _startNewChat,
                  icon: const Icon(Icons.add),
                  label: const Text("New Chat"),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFE0263C),
                    foregroundColor: const Color(0xFFFFFFFF),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: _pastSessions.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(24.0),
                      child: Text(
                        "Your past conversations will show up here.",
                        style: TextStyle(color: Colors.grey),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      itemCount: _pastSessions.length,
                      itemBuilder: (context, index) {
                        final session = _pastSessions[index];
                        final firstQuestion =
                            session.isNotEmpty ? session.first.question : "Chat";
                        final lastAnswer =
                            session.isNotEmpty ? session.last.answer : "";
                        return ListTile(
                          leading: const CircleAvatar(
                            backgroundColor: Color(0xFFEDE7FA),
                            child: Text(' 🕸', style: TextStyle(fontSize: 16)),
                          ),
                          title: Text(
                            firstQuestion,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w500),
                          ),
                          subtitle: Text(
                            lastAnswer,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: Colors.grey[600]),
                          ),
                          onTap: () => _openSession(index),
                        );
                      },
                    ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(20.0),
              child: _buildLanguagePicker(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLanguagePicker() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1A1A),
        borderRadius: BorderRadius.circular(30),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<AppLanguage>(
          value: _selectedLanguage,
          isExpanded: true,
          dropdownColor: const Color(0xFF1A1A1A),
          icon: const Icon(Icons.expand_more, color: Color(0xFFE0263C)),
          items: supportedLanguages.map((lang) {
            return DropdownMenuItem(
              value: lang,
              child: Text(lang.label, style: const TextStyle(color: Colors.white)),
            );
          }).toList(),
          onChanged: (lang) {
            if (lang != null) {
              setState(() => _selectedLanguage = lang);
            }
          },
        ),
      ),
    );
  }

  Widget _buildTextInputRow() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1A1A),
        borderRadius: BorderRadius.circular(30),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _textController,
              style: const TextStyle(color: Colors.white),
              decoration: const InputDecoration(
                hintText: "Type a message...",
                hintStyle: TextStyle(color: Colors.grey),
                border: InputBorder.none,
              ),
              onSubmitted: (_) => _sendTypedMessage(),
              textInputAction: TextInputAction.send,
            ),
          ),
          IconButton(
            icon: const Icon(Icons.send, color: Color(0xFFE0263C)),
            onPressed: _sendTypedMessage,
          ),
        ],
      ),
    );
  }

  Widget _buildConversationArea() {
    if (_history.isEmpty && !_isThinking) {
      return Center(
        child: SingleChildScrollView(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.topCenter,
                children: [
                  SizedBox(
                  height: 180,
                  width: 180,
               child: Image.asset(
                    'lib/assets/spiderman_transparent.png',
                    fit: BoxFit.contain,
                  ),
                ),
                  if (_showGreetingBubble)
                    Positioned(
                      top: -10,
                      child: AnimatedOpacity(
                        opacity: _showGreetingBubble ? 1 : 0,
                        duration: const Duration(milliseconds: 400),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(20),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.1),
                                blurRadius: 8,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          child: const Text(
                            "Hi! 👋",
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                "Tap the mic and ask me anything",
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16, color: Colors.grey[600]),
              ),
            ],
          ),
        ),
      );
    }

    return ListView(
      children: [
        for (final msg in _history) ...[
          _buildBubble(msg.question, isUser: true),
          const SizedBox(height: 14),
          _buildBubble(msg.answer, isUser: false),
          const SizedBox(height: 14),
        ],
        if (_isThinking)
          Row(
            children: const [
              Text(' 🕸', style: TextStyle(fontSize: 26)),
              SizedBox(width: 10),
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ],
          ),
      ],
    );
  }

  Widget _buildBubble(String text, {required bool isUser}) {
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!isUser) ...[
            const Text(' 🕸', style: TextStyle(fontSize: 26)),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: isUser ? const Color(0xFFE0263C) : const Color(0xFF1A1A1A),
                borderRadius: BorderRadius.circular(18),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.05),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Text(
                text,
                style: const TextStyle(
                  fontSize: 16,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMicButton() {
    return Column(
      children: [
       SizedBox(
          width: 90,
          height: 90,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (_isListening)
                AnimatedBuilder(
                  animation: _pulseController,
                  builder: (context, child) {
                    return Container(
                      width: 54 + (_pulseController.value * 30),
                      height: 54 + (_pulseController.value * 30),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xFFE05C5C)
                            .withOpacity(0.25 * (1 - _pulseController.value)),
                      ),
                    );
                  },
                ),
              GestureDetector(
                onTap: _isListening ? _stopListening : _startListening,
                child: Container(
                  width: 78,
                  height: 78,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _isListening ? const Color(0xFFB3001B) : const Color(0xFFE0263C),
                    boxShadow: [
                      BoxShadow(
                        color: (_isListening ? const Color(0xFFB3001B) : const Color(0xFFE0263C))
                            .withOpacity(0.35),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Icon(
                    _isListening ? Icons.mic : Icons.mic_none,
                    size: 34,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
        ),
        Text(
          _isListening ? "Listening… tap to stop" : "Tap to speak",
          style: TextStyle(color: Colors.grey[600], fontSize: 13),
        ),
      ],
    );
  }
}