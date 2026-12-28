{{flutter_js}}
{{flutter_build_config}}

// Flutter normally fetches its drawing engine, and fonts for characters the
// app's own lack, from Google. The app has to work offline and tell nobody
// that it is being used, so both come from the app itself. There are no extra
// fonts there: a character that none of the app's fonts has shows as a box.
_flutter.loader.load({
  config: {
    canvasKitBaseUrl: "canvaskit/",
    fontFallbackBaseUrl: "fonts/",
  },
});
