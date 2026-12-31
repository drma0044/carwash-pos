# Security

Please do not report security problems in a public issue. Use **Report a vulnerability** in the repository's Security tab.

If you run this system:

- Deploy `firestore.rules` before adding real data.
- Keep the service account key and API keys in Worker secrets, never in the app or the web pages.
- Replace the Turnstile test key. It accepts every request.
