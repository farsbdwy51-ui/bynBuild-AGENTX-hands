# AGENTX Hands

Arabic phone-control agent for Android. You type a command in Arabic; the app reads the
current screen through an AccessibilityService, sends the screen tree plus the command to
Gemini (OpenAI-compatible endpoint), and executes the returned action (tap, type, swipe,
scroll, back, home, open app), then repeats.

Limits: it operates other apps like a hand (taps and typing), it does not modify another
app's code or settings. Password fields, banking/payment screens, and destructive actions
are blocked or require confirmation.

Setup: install the APK, open it, enable the accessibility service, then enter your API key,
base URL and model in the settings dialog.
