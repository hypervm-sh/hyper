#!/usr/bin/env bash
# HTTP route checks based on the README Quick Start:
#   OciLoader.load("docker.io/library/alpine:3.19") -> %Hyper.Vm.Spec{type: :micro} -> exec ["/bin/echo", "hello"]
#
#   ./test_http_routes.sh                                  # self-contained node + stateful seams (2xx lifecycle + error branches)
#   ./test_http_routes.sh --url http://127.0.0.1:5000       # external live node (no seams): real Quick Start create/exec/stop + error checks
#   BASE_URL=http://127.0.0.1:5000 ./test_http_routes.sh    # same via env
set -euo pipefail

info() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
fail() { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

step() { printf '\n\033[1;32mStep %s:\033[0m %s\n' "$1" "$2"; }

usage() {
  sed -n 's/^#   //p' "$0"
}

pid_gone() {
  local state
  state="$(ps -o stat= -p "$1" 2>/dev/null || true)"
  case "$state" in
    ""|Z*) return 0 ;;
    *) return 1 ;;
  esac
}

TMP_DIR=""
BEAM_PID=""
STATUS=""
BODY_FILE=""
CREATED_VM_IDS=""

QS_IMAGE="docker.io/library/alpine:3.19"
QS_INSTANCE_TYPE="micro"
# Equivalent to %Hyper.Vm.Spec{boot_args: nil} (BootSpec's default cmdline); VerifyRequest rejects nil/"".
QS_BOOT_ARGS="reboot=k panic=1 pci=off init=/hyper-init"
QS_EXEC_BODY='{"argv":["/bin/echo","hello"]}'

qs_create_body() {
  jq -nc --arg image "$QS_IMAGE" --arg type "$QS_INSTANCE_TYPE" --arg boot "$QS_BOOT_ARGS" \
    '{image: $image, instance_type: $type, boot_args: $boot}'
}

cleanup() {
  local id
  for id in ${CREATED_VM_IDS:-}; do
    [ -n "$id" ] || continue
    info "Cleanup: stopping still-running VM $id on $BASE_URL"
    curl -sS -m 15 -X POST -H 'content-type: application/json' -d '{}' \
      "$BASE_URL/v0/vms/$id/stop" >/dev/null 2>&1 || true
  done
  CREATED_VM_IDS=""
  if [ -n "${BEAM_PID:-}" ] && ! pid_gone "$BEAM_PID"; then
    kill -TERM "$BEAM_PID" 2>/dev/null || true
    for _ in $(seq 1 25); do
      pid_gone "$BEAM_PID" && break
      sleep 0.2
    done
    kill -KILL "$BEAM_PID" 2>/dev/null || true
    wait "$BEAM_PID" 2>/dev/null || true
  fi
  if [ -n "${TMP_DIR:-}" ] && [ -d "$TMP_DIR" ]; then
    rm -rf "$TMP_DIR"
  fi
}

# 4th arg is Content-Type (omit arg for application/json, pass "" to send no Content-Type header); 5th arg is curl timeout seconds.
request() {
  local method="$1" path="$2" body="${3:-}" ct="${4-application/json}" timeout_s="${5:-10}"
  local args=(-sS -m "$timeout_s" -X "$method" -o "$BODY_FILE" -w '%{http_code}')
  if [ -n "$body" ]; then
    if [ -n "$ct" ]; then
      args+=(-H "content-type: $ct")
    fi
    args+=(--data "$body")
  fi
  if ! STATUS="$(curl "${args[@]}" "$BASE_URL$path")"; then
    printf 'Body (if any):\n' >&2
    cat "$BODY_FILE" >&2 2>/dev/null || true
    echo >&2
    fail "curl failed for $method $BASE_URL$path (server unreachable, hung, or timed out after ${timeout_s}s)"
  fi
}

show_response() {
  printf '  HTTP %s  ' "$STATUS"
  jq -c 'if (.paths? | type) == "object" then {openapi, info, paths: (.paths | keys), component_schemas: (.components.schemas | keys)} else . end' "$BODY_FILE"
}

expect_status() {
  local expected="$1"
  if [ "$STATUS" != "$expected" ]; then
    printf 'Expected HTTP %s, got %s\nBody:\n' "$expected" "$STATUS" >&2
    cat "$BODY_FILE" >&2
    echo >&2
    fail "unexpected HTTP status"
  fi
}

expect_jq() {
  local filter="$1"
  if ! jq -e "$filter" "$BODY_FILE" >/dev/null 2>&1; then
    printf 'jq assertion failed: %s\nBody:\n' "$filter" >&2
    cat "$BODY_FILE" >&2
    echo >&2
    fail "response body did not match assertion"
  fi
}

check_openapi_document() {
  expect_jq '
    (.openapi | startswith("3."))
    and (.paths | length == 10)
    and ([
      "/healthz",
      "/readyz",
      "/openapi",
      "/v0/vms",
      "/v0/vms/{id}",
      "/v0/vms/{vm_id}/fork",
      "/v0/vms/{vm_id}/stop",
      "/v0/vms/{vm_id}/set_firewall",
      "/v0/vms/{vm_id}/usage",
      "/v0/vms/{vm_id}/exec"
    ] - (.paths | keys) == [])
    and (.paths["/v0/vms"] | has("get") and has("post"))
  '
}

check_post_400_causes() {
  local create_body="$1"
  local without_boot naive_spec_keys
  without_boot="$(jq -c 'del(.boot_args)' <<< "$create_body")"
  naive_spec_keys="$(jq -nc --arg img "$QS_IMAGE" --arg b "$QS_BOOT_ARGS" \
    '{img_id: $img, type: "micro", boot_args: $b}')"

  info "400 cause A: omitting boot_args (README Spec defaults boot_args to nil, HTTP VerifyRequest requires non-empty string)"
  request POST /v0/vms "$without_boot"
  expect_status 400
  show_response

  info "400 cause B: using %Hyper.Vm.Spec{} keys img_id/type instead of HTTP keys image/instance_type"
  request POST /v0/vms "$naive_spec_keys"
  expect_status 400
  show_response

  info "400 cause C: POST with Content-Type: application/json but empty body (empty body_params -> VerifyRequest 400)"
  STATUS="$(curl -sS -m 10 -X POST -H 'content-type: application/json' -o "$BODY_FILE" -w '%{http_code}' "$BASE_URL/v0/vms")"
  expect_status 400
  show_response

  info "Note: curl -d without -H 'Content-Type: application/json' sends application/x-www-form-urlencoded."
  info "Plug.Parsers raises UnsupportedMediaTypeError which handle_errors turns into HTTP 500 (not 415/400) today:"
  request POST /v0/vms "$create_body" ""
  show_response
}

write_seam_boot_script() {
  cat > "$TMP_DIR/boot_server.exs" <<'ELIXIR'
port = String.to_integer(System.fetch_env!("TEST_HTTP_PORT"))

Application.put_env(:hyper, Hyper.Cfg.Http,
  enabled: true,
  port: port,
  http_server_opts: [ip: {127, 0, 0, 1}]
)
Application.put_env(:hyper, Hyper.Cfg.Grpc, enabled: false)

{:ok, store} = Agent.start_link(fn -> %{seq: 0, vms: %{}} end)

Application.put_env(:hyper, Hyper.Http.Server,
  ready: fn -> {:ok, %{}} end,
  list_vms: fn _page_size, _token ->
    vms = Agent.get(store, fn s -> s.vms |> Map.keys() |> Enum.sort() |> Enum.map(&%{vm_id: &1}) end)
    {:ok, vms, ""}
  end,
  create_vm: fn payload ->
    id =
      Agent.get_and_update(store, fn s ->
        id = "vm-" <> Integer.to_string(s.seq + 1)
        {id, %{seq: s.seq + 1, vms: Map.put(s.vms, id, %{image: payload["image"]})}}
      end)

    {:created, id, "node@127.0.0.1", "2001:db8::1"}
  end,
  get_vm: fn id ->
    Agent.get(store, fn s ->
      if Map.has_key?(s.vms, id), do: {:found, "node@127.0.0.1"}, else: :not_found
    end)
  end,
  fork_vm: fn id ->
    Agent.get_and_update(store, fn s ->
      if Map.has_key?(s.vms, id) do
        cid = "vm-" <> Integer.to_string(s.seq + 1)
        {{:forked, cid}, %{seq: s.seq + 1, vms: Map.put(s.vms, cid, %{forked_from: id})}}
      else
        {{:error, :machine_unreachable}, s}
      end
    end)
  end,
  stop_vm: fn id ->
    Agent.get_and_update(store, fn s ->
      if Map.has_key?(s.vms, id) do
        {:ok, %{s | vms: Map.delete(s.vms, id)}}
      else
        {{:error, :not_found}, s}
      end
    end)
  end,
  set_firewall: fn id, fw ->
    Agent.get_and_update(store, fn s ->
      case Map.fetch(s.vms, id) do
        {:ok, vm} -> {:ok, %{s | vms: Map.put(s.vms, id, Map.put(vm, :firewall, fw))}}
        :error -> {{:error, :not_found}, s}
      end
    end)
  end,
  get_vm_usage: fn id ->
    Agent.get(store, fn s -> if Map.has_key?(s.vms, id), do: {:ok, 12_345}, else: :not_found end)
  end,
  exec_vm: fn id, argv, _opts ->
    Agent.get(store, fn s ->
      if Map.has_key?(s.vms, id) do
        out = if argv == ["/bin/echo", "hello"], do: "hello\n", else: Enum.join(argv, " ") <> "\n"
        {:stdout, out, 0}
      else
        {:error, :node_unreachable}
      end
    end)
  end
)

{:ok, _} = Application.ensure_all_started(:hyper)
IO.puts("Seam HTTP server listening on 127.0.0.1:#{port}")
Process.sleep(:infinity)
ELIXIR
}

start_seam_server() {
  have mix || fail "mix is required to start the self-contained server"
  have python3 || fail "python3 is required to pick a free local port"

  local port
  port="$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()')"
  BASE_URL="http://127.0.0.1:$port"

  write_seam_boot_script
  info "Starting isolated Hyper HTTP server on $BASE_URL (stateful seams, no real VMs)"
  # --no-compile avoids re-running the guest_agent_build Cargo compiler, which can block on a Cargo lock.
  TEST_HTTP_PORT="$port" MIX_ENV=test mix run --no-compile --no-deps-check --no-start "$TMP_DIR/boot_server.exs" \
    > "$TMP_DIR/beam.log" 2>&1 &
  BEAM_PID=$!

  local ready=0
  for _ in $(seq 1 180); do
    if pid_gone "$BEAM_PID"; then
      cat "$TMP_DIR/beam.log" >&2
      fail "background BEAM exited before becoming ready"
    fi
    if curl -fsS -m 1 "$BASE_URL/healthz" >/dev/null 2>&1; then
      ready=1
      break
    fi
    sleep 0.5
  done

  if [ "$ready" -ne 1 ]; then
    tail -n 80 "$TMP_DIR/beam.log" >&2 || true
    fail "server did not become ready on $BASE_URL within 90s"
  fi
  info "Server is up (BEAM pid $BEAM_PID)"
}

run_seam_steps() {
  local vm_id child_id create_body firewall_body

  create_body="$(qs_create_body)"
  firewall_body='{"firewall":{"inbound":[{"protocol":"tcp","ports":[80,443]}],"outbound":false}}'

  step "1/14" "Liveness: GET /healthz"
  request GET /healthz
  expect_status 200
  expect_jq '.status == "Hyper System is live"'
  show_response

  step "2/14" "Readiness: GET /readyz"
  request GET /readyz
  expect_status 200
  expect_jq '.status | type == "string"'
  show_response

  step "3/14" "OpenAPI spec: GET /openapi (all 10 paths + 11 operations)"
  request GET /openapi
  expect_status 200
  check_openapi_document
  show_response

  step "4/14" "List VMs while empty: GET /v0/vms"
  request GET /v0/vms
  expect_status 200
  expect_jq '.vms == [] and (.next_page_token | type == "string")'
  show_response

  step "5/14" "Why Quick Start POST /v0/vms returns 400 (3 common causes)"
  check_post_400_causes "$create_body"

  step "6/14" "README Quick Start VM create: POST /v0/vms ($create_body)"
  request POST /v0/vms "$create_body"
  expect_status 201
  expect_jq '.status == "created" and (.vm_id | type == "string") and (.ip_address | type == "string")'
  show_response
  vm_id="$(jq -r '.vm_id' "$BODY_FILE")"
  info "Captured VM_ID=$vm_id"

  step "7/14" "List VMs now contains created VM: GET /v0/vms"
  request GET /v0/vms
  expect_status 200
  expect_jq '(.vms | type == "array") and (.next_page_token | type == "string")'
  if ! jq -e --arg id "$vm_id" '.vms | any(.vm_id == $id)' "$BODY_FILE" >/dev/null; then
    cat "$BODY_FILE" >&2
    echo >&2
    fail "created VM $vm_id not found in list response"
  fi
  show_response

  step "8/14" "Get VM: GET /v0/vms/$vm_id"
  request GET "/v0/vms/$vm_id"
  expect_status 200
  expect_jq '.status == "Found" and (.vm | type == "string")'
  show_response

  step "9/14" "Fork VM: POST /v0/vms/$vm_id/fork"
  request POST "/v0/vms/$vm_id/fork" '{}'
  expect_status 200
  expect_jq '.status == "Forked" and (.vm | type == "string")'
  show_response
  child_id="$(jq -r '.vm' "$BODY_FILE")"
  [ "$child_id" != "$vm_id" ] || fail "fork returned parent id ($child_id)"
  info "Captured child vm_id=$child_id; verifying child exists via GET"
  request GET "/v0/vms/$child_id"
  expect_status 200
  show_response

  step "10/14" "Set firewall validation then success: PUT /v0/vms/$vm_id/set_firewall"
  request PUT "/v0/vms/$vm_id/set_firewall" '{}'
  expect_status 400
  expect_jq '.error.code == "Bad Request"'
  show_response
  request PUT "/v0/vms/$vm_id/set_firewall" "$firewall_body"
  expect_status 200
  expect_jq '.status == "Firewall set"'
  show_response

  step "11/14" "VM usage: GET /v0/vms/$vm_id/usage"
  request GET "/v0/vms/$vm_id/usage"
  expect_status 200
  expect_jq '.vm_usage | type == "number"'
  show_response

  step "12/14" "README Quick Start exec [\"/bin/echo\", \"hello\"]: POST /v0/vms/$vm_id/exec"
  request POST "/v0/vms/$vm_id/exec" '{}'
  expect_status 400
  expect_jq '.error.code == "Bad Request"'
  show_response
  request POST "/v0/vms/$vm_id/exec" "$QS_EXEC_BODY"
  expect_status 200
  expect_jq '.status == "stdout" and .output == "hello\n" and .exit_code == 0'
  show_response

  step "13/14" "Stop VM: POST /v0/vms/$vm_id/stop"
  request POST "/v0/vms/$vm_id/stop" '{}'
  expect_status 200
  expect_jq '.status == "Machine stopped"'
  show_response

  step "14/14" "Post-stop and error branches (404 / 503 / 500 on stopped or unknown VMs)"
  request GET "/v0/vms/$vm_id"
  expect_status 404
  expect_jq '.error.code == "Not Found"'
  show_response

  request POST "/v0/vms/$vm_id/stop" '{}'
  expect_status 404
  show_response

  request POST "/v0/vms/$vm_id/exec" "$QS_EXEC_BODY"
  expect_status 503
  expect_jq '.error | (.code | type == "string") and (.message | type == "string")'
  show_response

  request POST "/v0/vms/does-not-exist/fork" '{}'
  expect_status 500
  expect_jq '.error.code == "Machine Unreachable"'
  show_response

  request PUT "/v0/vms/does-not-exist/set_firewall" "$firewall_body"
  expect_status 404
  show_response

  info "Child VM $child_id is independent of parent stop: GET /v0/vms/$child_id"
  request GET "/v0/vms/$child_id"
  expect_status 200
  show_response

  info "PASS: all steps succeeded in seam mode ($BASE_URL). Throwaway server will now be stopped."
}

run_live_quick_start_lifecycle() {
  local vm_id="$1" exec_attempts
  local live_firewall_body='{"firewall":{"inbound":[{"protocol":"tcp","ports":[80]}],"outbound":false}}'

  CREATED_VM_IDS="$CREATED_VM_IDS $vm_id"

  step "7/12" "Quick Start: get created VM (GET /v0/vms/$vm_id)"
  request GET "/v0/vms/$vm_id" '' 'application/json' 15
  expect_status 200
  expect_jq '.status == "Found" and (.vm | type == "string")'
  show_response

  step "8/12" "Quick Start: exec [\"/bin/echo\", \"hello\"] on real VM (retrying while guest agent comes up)"
  exec_attempts=0
  while [ "$exec_attempts" -lt 20 ]; do
    exec_attempts=$((exec_attempts + 1))
    request POST "/v0/vms/$vm_id/exec" "$QS_EXEC_BODY" 'application/json' 45
    [ "$STATUS" = "200" ] && break
    sleep 3
  done
  show_response
  expect_status 200
  expect_jq '.output == "hello\n" and .exit_code == 0'

  step "9/12" "VM usage on live VM: GET /v0/vms/$vm_id/usage"
  request GET "/v0/vms/$vm_id/usage" '' 'application/json' 15
  show_response
  expect_status 200
  expect_jq '.vm_usage | type == "number"'

  step "10/12" "Firewall on live VM: PUT /v0/vms/$vm_id/set_firewall"
  request PUT "/v0/vms/$vm_id/set_firewall" "$live_firewall_body" 'application/json' 15
  show_response
  expect_status 200
  expect_jq '.status == "Firewall set"'

  step "11/12" "Stop created VM: POST /v0/vms/$vm_id/stop"
  request POST "/v0/vms/$vm_id/stop" '{}' 'application/json' 30
  expect_status 200
  expect_jq '.status == "Machine stopped"'
  show_response
  CREATED_VM_IDS="${CREATED_VM_IDS/ $vm_id/}"

  local gone=0
  for _ in $(seq 1 15); do
    request GET "/v0/vms/$vm_id" '' 'application/json' 15
    [ "$STATUS" = "404" ] && gone=1 && break
    sleep 1
  done
  show_response
  [ "$gone" = "1" ] || fail "stopped VM $vm_id still resolves after 15s"
  info "Quick Start create -> get -> exec (hello) -> usage -> set_firewall -> stop verified on a real VM."
}

run_external_steps() {
  local missing="nonexistent-vm-script" firewall_body create_body vm_id create_err
  local lifecycle_failed=""

  create_body="$(qs_create_body)"
  firewall_body='{"firewall":{"inbound":[{"protocol":"tcp","ports":[80]}],"outbound":false}}'

  step "1/12" "Liveness: GET /healthz"
  if ! curl -fsS -m 5 -o /dev/null "$BASE_URL/healthz" 2>/dev/null; then
    fail "cannot reach $BASE_URL/healthz. Check http_server.enabled/port and that no BEAM listening on this port is in stopped state (ps -eo pid,stat,args | grep '[b]eam.smp')."
  fi
  request GET /healthz
  expect_status 200
  expect_jq '.status == "Hyper System is live"'
  show_response

  step "2/12" "Readiness: GET /readyz (accepts 200 ready or 503 not-ready and reports it)"
  request GET /readyz
  show_response
  if [ "$STATUS" = "200" ]; then
    info "Readiness is 200 (DB and cluster checks up)."
  elif [ "$STATUS" = "503" ]; then
    info "Readiness is 503 (DB or cluster check down) — expected when Postgres/cluster is unavailable."
  else
    expect_status 200
  fi

  step "3/12" "OpenAPI spec: GET /openapi"
  request GET /openapi
  if [ "$STATUS" = "404" ]; then
    fail "GET /openapi returned 404 — this node is running pre-Plan-2 code; restart iex -S mix and re-run."
  fi
  expect_status 200
  check_openapi_document
  show_response

  step "4/12" "List VMs: GET /v0/vms?page_size=5"
  request GET '/v0/vms?page_size=5'
  expect_status 200
  expect_jq '(.vms | type == "array") and (.next_page_token | type == "string")'
  show_response

  step "5/12" "Why POST /v0/vms returns 400 (from Quick Start)"
  check_post_400_causes "$create_body"

  step "6/12" "Real README Quick Start: POST /v0/vms ($create_body)"
  info "Copy-paste equivalent:"
  printf "  curl -sS -X POST '%s/v0/vms' -H 'Content-Type: application/json' -d '%s'\n" "$BASE_URL" "$create_body"
  request POST /v0/vms "$create_body" 'application/json' 300
  show_response

  if [ "$STATUS" = "201" ]; then
    vm_id="$(jq -r '.vm_id' "$BODY_FILE")"
    if run_live_quick_start_lifecycle "$vm_id"; then
      :
    else
      lifecycle_failed=1
    fi
  elif [ "$STATUS" = "400" ]; then
    fail "valid Quick Start payload returned 400 — VerifyRequest rejected it unexpectedly"
  else
    create_err="$(jq -r '.error.message // ""' "$BODY_FILE" 2>/dev/null || true)"
    info "Quick Start POST failed after validation with HTTP $STATUS: $create_err"
    info "Continuing with non-destructive error-branch checks on an unknown VM id; will exit non-zero at the end."
    lifecycle_failed=1
  fi

  step "12/12" "Route error branches on unknown VM $missing (404 / 500 / 503 / 400)"
  request GET "/v0/vms/$missing"
  expect_status 404
  expect_jq '.error.code == "Not Found"'
  show_response

  request POST "/v0/vms/$missing/stop" '{}'
  expect_status 404
  expect_jq '.error.code == "Not Found"'
  show_response

  request GET "/v0/vms/$missing/usage"
  expect_status 404
  expect_jq '.error.code == "Not Found"'
  show_response

  request PUT "/v0/vms/$missing/set_firewall" '{}'
  expect_status 400
  show_response

  request PUT "/v0/vms/$missing/set_firewall" "$firewall_body"
  expect_status 404
  expect_jq '.error.code == "Not Found"'
  show_response

  request POST "/v0/vms/$missing/exec" '{}'
  expect_status 400
  show_response

  request POST "/v0/vms/$missing/exec" "$QS_EXEC_BODY"
  expect_status 503
  show_response

  request POST "/v0/vms/$missing/fork" '{}'
  if [ "$STATUS" != "500" ]; then
    info "fork on unknown VM returned HTTP $STATUS (expected 500 while fork_vm handler lacks a :not_found branch)"
  fi
  show_response

  if [ -n "$lifecycle_failed" ]; then
    printf '\n' >&2
    fail "Quick Start VM lifecycle did not complete over HTTP against $BASE_URL (see step output above)."
  fi

  info "PASS: README Quick Start + route checks succeeded against $BASE_URL (all VMs created by this script were stopped)."
}

main() {
  local url_arg=""

  while [ $# -gt 0 ]; do
    case "$1" in
      --url)
        [ $# -ge 2 ] || fail "--url requires a URL argument"
        url_arg="$2"
        shift 2
        ;;
      -h|--help)
        usage
        exit 0
        ;;
      *)
        fail "unknown argument: $1 (use --help)"
        ;;
    esac
  done

  have curl || fail "curl is required"
  have jq || fail "jq is required"

  TMP_DIR="$(mktemp -d)"
  BODY_FILE="$TMP_DIR/body.json"
  trap cleanup EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM

  if [ -n "$url_arg" ] || [ -n "${BASE_URL:-}" ]; then
    BASE_URL="${url_arg:-$BASE_URL}"
    BASE_URL="${BASE_URL%/}"
    info "Running external mode against $BASE_URL (no seams, real README Quick Start + route error checks)"
    run_external_steps
  else
    BASE_URL=""
    start_seam_server
    run_seam_steps
  fi
}

main "$@"
