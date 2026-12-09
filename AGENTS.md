# Quickies Android

The primary repository is https://github.com/ravinderthakur0/qucikeisapp_chatgpt on main.

Use JDK 21, Node.js 22 and the checked-in Gradle and npm lock files. Run `bash scripts/setup-android.sh` in a new Linux cloud environment before building. The README lists verification commands.

Keep the application ID and pinned APK signing certificate unchanged so updates install over prior builds. Keep secrets in GitHub Actions Secrets or Firebase Secret Manager. Use the demo Firebase project for rules tests. Production deployment, paid services and billing changes require the owner's approval.
