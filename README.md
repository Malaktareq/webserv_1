# webserv_shared

Action-layer prototype for a `webserv` architecture with:
- config parsing and location matching,
- request-to-action decision,
- polymorphic handlers (`AHandler` + concrete handlers),
- and an interactive action loop for testing behavior quickly.

This repository currently focuses on handler/action correctness and structure.

## Build

From the project root:

```bash
make
```

Binary produced: `http_explorer`

## Run

```bash
./http_explorer <config_path>
```

Examples:
- `./http_explorer config/web.conf`
- `./http_explorer config/abeer.conf`

Then use the interactive action loop input format:

```text
<port> <method> <url_path> [body_text]
```

Examples:
- `8080 GET /images/pic.jpg`
- `8080 GET /images/`
- `8080 POST /images/upload hello_world`
- `8080 DELETE /images/pic.jpg`

## Current architecture

### Decision layer

`Decision::decide(...)` selects one of:
- `ACTION_STATIC_FILE`
- `ACTION_DIRECTORY`
- `ACTION_CGI`
- `ACTION_UPLOAD`
- `ACTION_DELETE`
- `ACTION_ERROR`

It also validates method authorization and max body size before dispatch.

Reference: [src/decision.cpp](src/decision.cpp)

### Handler layer

All action handlers inherit from `AHandler`.

Base context members are now:
- `request`
- `location`
- `server`
- `resolved_path`

Reference: [include/handler.hpp](include/handler.hpp)

Concrete handlers:
- `StaticFileHandler`
- `DirectoryHandler`
- `UploadHandler`
- `DeleteHandler`
- `CgiHandler`

Each handler returns an `ActionResult` with:
- `status`
- `body`
- `headers`
- `use_file` / `file_path_to_send`

### Dispatch flow

1. Parse action-loop input into `Request`.
2. Match server by port.
3. Match best location by prefix.
4. Resolve filesystem path.
5. Run `Decision::decide(...)`.
6. Instantiate selected handler and call `handle()`.

Reference: [src/action_loop.cpp](src/action_loop.cpp)

## Config directives (supported in parser)

Server-level (main ones):
- `host`
- `port` / `listen`
- `root`
- `index`
- `client_max_body_size`
- `cgi_extension`
- `error_page`

Location-level (main ones):
- `root`
- `index`
- `autoindex`
- `allowed_methods` / `allow_methods`
- `upload_enabled` / `upload_enable` / `upload`
- `upload_path` / `upload_store`
- `max_body_size`
- `cgi_extension` / `cgi`
- `redirect`

Reference: [src/config.cpp](src/config.cpp)

## Notes

- This is currently a synchronous/blocking action prototype (not event-loop CGI yet).
- `ErrorHandler` class is not implemented yet; handlers return status through `ActionResult`.
- Build target currently compiles successfully with `make`.

## Planned next improvements

- Add dedicated `ErrorHandler` that consumes `server.error_pages`.
- Centralize common path join/normalization utility to reduce duplication.
- Introduce non-blocking CGI execution for production-style I/O behavior.
