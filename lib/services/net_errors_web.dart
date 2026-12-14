/// In the browser, network failures arrive as http ClientException (handled by the caller).
bool isPlatformNetworkError(Object e) => false;
