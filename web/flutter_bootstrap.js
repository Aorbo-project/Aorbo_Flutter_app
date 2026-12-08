{{flutter_js}}
{{flutter_build_config}}

// Owner, 8 Dec 2026: on a laptop the grey sides were wasted. Wide screens (index.html sets
// `aorbo-wide`) run the app inside #app-host, between our side panels; phones and the
// website's embedded frame run full page, exactly as before.
var aorboHost = document.documentElement.classList.contains('aorbo-wide')
  ? document.getElementById('app-host')
  : null;

_flutter.loader.load({
  serviceWorkerSettings: {
    serviceWorkerVersion: {{flutter_service_worker_version}},
  },
  onEntrypointLoaded: async function (engineInitializer) {
    var appRunner = await engineInitializer.initializeEngine(aorboHost ? { hostElement: aorboHost } : {});
    await appRunner.runApp();
  },
});
