// Default Groq API key for the AI assistant, supplied at BUILD time so it is
// never committed to the repository:
//
//   flutter build apk --release --dart-define=GROQ_API_KEY=gsk_...
//
// If it's not provided, the assistant shows its setup screen and each person
// pastes their own free key from console.groq.com (stored only on their phone).
//
// SECURITY NOTE: a key passed this way still ships inside the APK, so anyone
// who obtains the APK could extract it. Only share such builds with family.
// If it is ever misused, regenerate the key at console.groq.com and rebuild.
const String kDefaultGroqApiKey = String.fromEnvironment('GROQ_API_KEY');
