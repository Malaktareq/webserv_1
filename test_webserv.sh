#!/bin/bash

HOST="${HOST:-localhost}"
PORT="${PORT:-8080}"
BASE_URL="http://$HOST:$PORT"
WEB_ROOT="${WEB_ROOT:-./www}"
CONFIG_PATH="${CONFIG_PATH:-config/web.conf}"
SERVER_BIN="${SERVER_BIN:-./webserv}"

CURL_CONNECT_TIMEOUT="${CURL_CONNECT_TIMEOUT:-2}"
CURL_MAX_TIME="${CURL_MAX_TIME:-8}"

AUTO_START_SERVER="${AUTO_START_SERVER:-1}"
OPEN_BROWSER="${OPEN_BROWSER:-1}"
REVIEW_BEFORE_FINISH="${REVIEW_BEFORE_FINISH:-1}"
BROWSER_PATH="${BROWSER_PATH:-/welcome.html}"
STRESS_REQUESTS="${STRESS_REQUESTS:-20}"

LAST_CURL_EXIT=0
LAST_CURL_NOTE=""
LAST_HTTP_CODE="000"

PASS_COUNT=0
FAIL_COUNT=0
TEST_COUNT=0

STARTED_SERVER=0
SERVER_PID=""

GREEN="\033[0;32m"
RED="\033[0;31m"
YELLOW="\033[1;33m"
CYAN="\033[0;36m"
NC="\033[0m"

info() {
    echo -e "${CYAN}$1${NC}"
}

warn() {
    echo -e "${YELLOW}$1${NC}"
}

pass() {
    PASS_COUNT=$((PASS_COUNT + 1))
    TEST_COUNT=$((TEST_COUNT + 1))
    echo -e "${GREEN}✔ $1${NC}"
}

fail() {
    FAIL_COUNT=$((FAIL_COUNT + 1))
    TEST_COUNT=$((TEST_COUNT + 1))
    if [ "${LAST_CURL_EXIT}" -ne 0 ]; then
        echo -e "${RED}✘ $1 [curl ${LAST_CURL_EXIT}: ${LAST_CURL_NOTE}]${NC}"
    else
        echo -e "${RED}✘ $1${NC}"
    fi
}

curl_code() {
    LAST_HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" \
        --connect-timeout "$CURL_CONNECT_TIMEOUT" \
        --max-time "$CURL_MAX_TIME" \
        "$@")
    LAST_CURL_EXIT=$?
    LAST_CURL_NOTE="ok"
    if [ "$LAST_CURL_EXIT" = "7" ]; then
        LAST_CURL_NOTE="couldn't connect to server"
    elif [ "$LAST_CURL_EXIT" = "28" ]; then
        LAST_CURL_NOTE="timed out waiting for HTTP response"
    elif [ "$LAST_CURL_EXIT" != "0" ]; then
        LAST_CURL_NOTE="curl command failed"
    fi
}

expect_status_in() {
    local label="$1"
    local accepted="$2"
    shift 2

    curl_code "$@"

    local code
    for code in $accepted; do
        if [ "$LAST_HTTP_CODE" = "$code" ]; then
            pass "$label (status $LAST_HTTP_CODE)"
            return
        fi
    done
    fail "$label (status $LAST_HTTP_CODE, expected: $accepted)"
}

cleanup() {
    rm -f test.txt bigfile .cgi_post.json .tmp_uploaded_file_for_delete.txt
    if [ "$STARTED_SERVER" -eq 1 ] && [ -n "$SERVER_PID" ]; then
        kill "$SERVER_PID" >/dev/null 2>&1 || true
        wait "$SERVER_PID" 2>/dev/null || true
        info "Stopped test-started server (pid $SERVER_PID)."
    fi
}

trap cleanup EXIT

wait_for_server() {
    local i
    for i in $(seq 1 25); do
        curl_code "$BASE_URL/"
        if [ "$LAST_CURL_EXIT" -eq 0 ]; then
            return 0
        fi
        sleep 0.2
    done
    return 1
}

start_server_if_needed() {
    curl_code "$BASE_URL/"
    if [ "$LAST_CURL_EXIT" -eq 0 ]; then
        info "Server already running at $BASE_URL"
        return 0
    fi

    if [ "$AUTO_START_SERVER" -ne 1 ]; then
        echo -e "${RED}Server is not reachable at $BASE_URL and AUTO_START_SERVER=0${NC}"
        exit 1
    fi

    if [ ! -x "$SERVER_BIN" ]; then
        echo -e "${RED}Cannot auto-start server: $SERVER_BIN not found/executable.${NC}"
        echo -e "${YELLOW}Tip: run 'make' first or set SERVER_BIN to the correct path.${NC}"
        exit 1
    fi

    info "Starting server: $SERVER_BIN $CONFIG_PATH"
    "$SERVER_BIN" "$CONFIG_PATH" > .webserv_test.log 2>&1 &
    SERVER_PID=$!
    STARTED_SERVER=1

    if ! wait_for_server; then
        echo -e "${RED}Failed to start server at $BASE_URL${NC}"
        echo -e "${YELLOW}Last server log lines:${NC}"
        tail -n 40 .webserv_test.log || true
        exit 1
    fi
}

open_browser_for_manual_review() {
    local target="$BASE_URL$BROWSER_PATH"
    if [ "$OPEN_BROWSER" -eq 1 ]; then
        if command -v xdg-open >/dev/null 2>&1; then
            xdg-open "$target" >/dev/null 2>&1 || true
            info "Opened browser at: $target"
        elif command -v gio >/dev/null 2>&1; then
            gio open "$target" >/dev/null 2>&1 || true
            info "Opened browser at: $target"
        else
            warn "No browser opener found. Open this URL manually: $target"
        fi
    else
        info "Browser auto-open disabled. Manual URL: $target"
    fi
}

test_www_files_coverage() {
    info "Coverage: GET all files in $WEB_ROOT"
    if [ ! -d "$WEB_ROOT" ]; then
        warn "Directory $WEB_ROOT not found, skipping file-coverage tests."
        return
    fi

    while IFS= read -r file; do
        rel="${file#${WEB_ROOT}/}"
        url="$BASE_URL/$rel"
        expect_status_in "GET /$rel" "200 301 302 403" "$url"
    done < <(find "$WEB_ROOT" -type f ! -name '.gitkeep' | sort)

    info "Coverage: GET directory routes from $WEB_ROOT"
    while IFS= read -r dir; do
        rel="${dir#${WEB_ROOT}}"
        [ -z "$rel" ] && rel="/"
        [ "$rel" != "/" ] && rel="$rel/"
        url="$BASE_URL$rel"
        expect_status_in "GET $rel" "200 301 302 403 404" "$url"
    done < <(find "$WEB_ROOT" -type d | sort)
}

test_core_http_behaviors() {
    info "Core HTTP behavior tests"

    expect_status_in "GET /" "200 301 302 403 404" "$BASE_URL/"
    expect_status_in "GET /notfound" "404" "$BASE_URL/notfound"
    expect_status_in "HEAD /" "200 301 302 403 404 405" -I "$BASE_URL/"

    echo "hello world" > test.txt
    expect_status_in "POST /upload (multipart)" "200 201 204 405 404" -X POST -F "file=@test.txt" "$BASE_URL/upload"

    expect_status_in "DELETE /upload/test.txt" "200 204 404 405" -X DELETE "$BASE_URL/upload/test.txt"

    expect_status_in "PUT / (method control)" "405 501" -X PUT "$BASE_URL/"

    dd if=/dev/zero bs=1M count=5 2>/dev/null > bigfile
    expect_status_in "POST large body (expect limit enforcement)" "413 400 405" -X POST --data-binary @bigfile "$BASE_URL/upload"
}

test_cgi_behaviors() {
    info "CGI tests"

    expect_status_in "GET /cgi-bin/database.py" "200 404 405" "$BASE_URL/cgi-bin/database.py"

    echo '{"username":"tester_user","password":"tester_pass"}' > .cgi_post.json
    expect_status_in "POST /cgi-bin/database.py (JSON)" "200 201 404 405" \
        -X POST -H "Content-Type: application/json" --data-binary @.cgi_post.json \
        "$BASE_URL/cgi-bin/database.py"
}

test_stress() {
    info "Stress test: $STRESS_REQUESTS parallel GET / requests"
    local pids=""
    local pid
    for i in $(seq 1 "$STRESS_REQUESTS"); do
        curl -s --connect-timeout "$CURL_CONNECT_TIMEOUT" --max-time 2 \
            "$BASE_URL/" > /dev/null 2>&1 &
        pids="$pids $!"
    done

    for pid in $pids; do
        wait "$pid" 2>/dev/null || true
    done

    expect_status_in "Server alive after stress" "200 301 302 403 404" "$BASE_URL/"
}

summary() {
    echo
    echo "========================================"
    echo "Total tests : $TEST_COUNT"
    echo -e "Passed      : ${GREEN}$PASS_COUNT${NC}"
    echo -e "Failed      : ${RED}$FAIL_COUNT${NC}"
    echo "========================================"

    if [ "$FAIL_COUNT" -eq 0 ]; then
        echo "DONE ✅"
    else
        echo "DONE with failures ❌"
        return 1
    fi
}

main() {
    info "Target: $BASE_URL"
    start_server_if_needed

    test_www_files_coverage
    test_core_http_behaviors
    test_cgi_behaviors
    test_stress

    open_browser_for_manual_review
    if [ "$REVIEW_BEFORE_FINISH" -eq 1 ] && [ -t 0 ]; then
        echo
        echo -e "${YELLOW}Browser opened for manual check.${NC}"
        read -r -p "Press ENTER to finish tests and cleanup... " _
    fi

    summary
}

main "$@"
