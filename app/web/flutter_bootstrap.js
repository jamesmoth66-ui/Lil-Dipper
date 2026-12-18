{{flutter_js}}
{{flutter_build_config}}

// Our own service worker (web/sw.js: offline start and reminders) instead of
// Flutter's deprecated one.
if ('serviceWorker' in navigator) {
  navigator.serviceWorker.register('sw.js').catch(() => {});
}
_flutter.loader.load({
  onEntrypointLoaded: async (engineInitializer) => {
    try {
      const appRunner = await engineInitializer.initializeEngine();
      await appRunner.runApp();
    } finally {
      // The app is running (or failed to start): remove the loading splash.
      document.getElementById('splash')?.remove();
    }
  },
});
