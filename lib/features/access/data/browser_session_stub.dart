bool supportsBrowserSession(Uri api) => false;

Future<T> lockBrowserSession<T>(Future<T> Function() action) => action();
