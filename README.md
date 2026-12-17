===================================================
Static HTTP Web Server (Raw Node.js Sockets)
===================================================

This is a production-ready static file server built entirely from scratch using the built-in Node.js 'net', 'fs', and 'path' modules. No external frameworks like Express were used.

[ Quick Start ]
1. Open your terminal in the project directory.
2. Run the server:
   node server.js
3. Open your browser and go to:
   http://127.0.0.1:8080/

Note: The server uses port 8080 by default to avoid requiring 'sudo' (root privileges). You can change it using environment variables:
   PORT=80 node server.js

[ Testing Commands ]
You can verify the server behavior using curl:
- Basic request: curl -v http://127.0.0.1:8080/
- Test keep-alive: curl -v -H "Connection: keep-alive" http://127.0.0.1:8080/
- Test 404: curl http://127.0.0.1:8080/nonexistent.html
- Test 405: curl -X POST http://127.0.0.1:8080/
- Test Path Traversal security: curl --path-as-is http://127.0.0.1:8080/../../../etc/passwd

To test concurrency (Load test):
   ab -n 1000 -c 100 http://127.0.0.1:8080/

[ Design & Implementation Decisions ]
1. Core Tech: Used the 'net' module because an HTTP server is essentially a TCP server that formats messages according to the HTTP protocol.
2. Concurrency: Node.js's native asynchronous Event Loop handles multiple simultaneous TCP connections seamlessly. No multi-threading logic was needed.
3. Keep-Alive: Implemented persistent connection logic by parsing the 'Connection' header. The socket is only destroyed using socket.end() if 'Connection: close' is explicitly requested or if it's HTTP/1.0 without a keep-alive header.
4. Security (Path Traversal): Used path.resolve() to flatten URLs. Before serving, the server strictly verifies that the resulting absolute path starts with the absolute path of the DOCUMENT_ROOT. If it doesn't, it blocks the request with a 403 Forbidden status.
5. Error Handling: Handled 404 (file not found) and 405 (method not allowed) explicitly to ensure the server gracefully rejects bad requests rather than crashing.