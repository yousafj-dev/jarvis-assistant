/// Language detection for Jarvis replies and voice selection.
///
/// The user speaks English, Roman Urdu and Urdu script. The voice
/// must match: Urdu script and Roman Urdu use the Urdu neural
/// voice, English uses the British neural voice.
enum JarvisLanguage { urdu, english }

/// True if [text] contains Urdu/Arabic script characters.
bool containsUrduScript(String text) {
  for (final unit in text.codeUnits) {
    if (unit >= 0x0600 && unit <= 0x06FF) return true; // Arabic block
    if (unit >= 0xFB50 && unit <= 0xFDFF) return true; // presentation A
    if (unit >= 0xFE70 && unit <= 0xFEFF) return true; // presentation B
  }
  return false;
}

/// Common Roman Urdu words. Deliberately excludes words that are
/// also ordinary English ("or", "to", "is") to avoid false hits.
const Set<String> _romanUrduWords = {
  'karo',
  'kar',
  'hai',
  'hain',
  'ho',
  'mera',
  'meri',
  'mujhe',
  'mjy',
  'batao',
  'btao',
  'kya',
  'kia',
  'kaise',
  'kese',
  'kab',
  'kahan',
  'kyun',
  'kyu',
  'aap',
  'tum',
  'yeh',
  'ye',
  'woh',
  'wo',
  'nahi',
  'nhe',
  'acha',
  'theek',
  'thk',
  'shukriya',
  'salam',
  'assalam',
  'subah',
  'raat',
  'aaj',
  'kal',
  'abhi',
  'phir',
  'aur',
  'lekin',
  'bhi',
  'toh',
  'chahiye',
  'lagao',
  'lgao',
  'kholo',
  'bhejo',
  'dekho',
  'suno',
  'bolo',
  'waqt',
  'mausam',
  'rasta',
  'naam',
  'kaam',
  'ghar',
  'paisa',
  'kitna',
  'kitni',
  'bohat',
  'bht',
  'zaroor',
  'sirf',
  'matlab',
  'mtlb',
  'wala',
  'wali',
  'raha',
  'rahi',
  'gaya',
  'gya',
  'dost',
  'bhai',
  'jalao',
  'bujhao',
  'band',
  'chalao',
  'diya',
  'liya',
  'kuch',
  'sab',
  'sb',
  'bajay',
  'baje',
};

/// Detect whether [text] is Urdu (script or Roman) or English.
JarvisLanguage detectLanguage(String text) {
  if (containsUrduScript(text)) return JarvisLanguage.urdu;
  final words = text
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z\s]'), ' ')
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  var hits = 0;
  for (final word in words) {
    if (_romanUrduWords.contains(word)) hits++;
  }
  // Two Roman Urdu words is a strong signal; one in a short
  // phrase (e.g. "alarm lagao") counts too.
  if (hits >= 2 || (hits == 1 && words.length <= 5)) {
    return JarvisLanguage.urdu;
  }
  return JarvisLanguage.english;
}

/// Pick a reply string: Roman Urdu for any Urdu input (the user's
/// preference — Urdu script replies are not wanted), else English.
/// [urduScript] is kept for call-site compatibility and unused.
String localizedReply(
  String userText, {
  required String english,
  required String romanUrdu,
  required String urduScript,
}) {
  if (containsUrduScript(userText)) return romanUrdu;
  if (detectLanguage(userText) == JarvisLanguage.urdu) return romanUrdu;
  return english;
}
