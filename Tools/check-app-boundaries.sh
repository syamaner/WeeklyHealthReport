#!/usr/bin/env bash
# App-level boundary checks.
# - WeeklyHealthReport/Presentation (including any subfolder) holds pure report
#   and export presentation types, so it may import Foundation only (#200).
#   `@preconcurrency import Foundation` and trailing comments are allowed.
# - WeeklyHealthReport/Models holds pure domain rules, so it never imports
#   HealthKit, SwiftUI or UIKit (#199, today-so-far contract section 7).
# - Background export diagnostic (#560 P1, docs/background-export-v1-p1.md section 4):
#   WeeklyHealthReport/BackgroundExport (including any subfolder) never imports Network,
#   DriveExportKit, DriveExportOAuth or AppAuth and never names a transport or provider type;
#   the diagnostics screen has no share, copy or Full Page action; and the coordinator imports
#   only Foundation, Combine and BackgroundExportDomain. One named exception (#560 P2 D15):
#   BackgroundExport/ExportNetworkPathMonitor.swift may import Network, but it may not name
#   URLSession, URLRequest, NWConnection or any Drive type, and may import no Drive module.
# - Cancellation by operation token (#560 P2, docs/background-export-v1-p2.md D1): no file
#   under WeeklyHealthReport calls the tokenless `requestCancellation()`, which cancels
#   whatever a shared Drive coordinator is running; app code passes its own operation token.
# - No automatic work in production (#560 P2 D10): under WeeklyHealthReport, constructing
#   `BackgroundExportCoordinator`, `FileExportQueueStore` or `DriveExportTransferAdapter`, and
#   `import BackgroundExportFileQueue`, appear only in the two Debug synthetic route files
#   (GoogleDrive/SyntheticTransferCheck.swift and Views/SyntheticTransferCheckView.swift).
# - The Debug route is contained (#560 P2 D15): no other file under WeeklyHealthReport names
#   `SyntheticTransferCheck`, and both route files are wholly inside `#if DEBUG`.
# Every rule has fixture self-tests, run before the real tree (set
# CHECK_APP_BOUNDARIES_ROOT to check another tree; the self-tests use it).
set -euo pipefail

script_path="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
repo_root="${CHECK_APP_BOUNDARIES_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
presentation="$repo_root/WeeklyHealthReport/Presentation"
models="$repo_root/WeeklyHealthReport/Models"

swift_files() {
  find "$1" -type f -name '*.swift' -print0 | sort -z
}

import_lines() {
  grep -nE '^[[:space:]]*(@[A-Za-z_]+[[:space:]]+)*import[[:space:]]' "$1" || true
}

# Fixture self-tests for the background export rules: a clean baseline must pass and each
# fixture must fail. They run once, against scratch trees, before the real tree is checked.
self_test_background_export() {
  local scratch base fixture status=0
  scratch="$(mktemp -d "${TMPDIR:-/tmp}/check-app-boundaries.XXXXXX")"
  base="$scratch/base"
  mkdir -p "$base/WeeklyHealthReport/Presentation" "$base/WeeklyHealthReport/Models" \
    "$base/WeeklyHealthReport/BackgroundExport/Nested" "$base/WeeklyHealthReport/Views"
  printf 'import Foundation\n' > "$base/WeeklyHealthReport/Presentation/Summary.swift"
  printf 'import Foundation\n' > "$base/WeeklyHealthReport/Models/Model.swift"
  printf 'import BackgroundExportDomain\nimport Combine\nimport Foundation // the coordinator\nstruct Coordinator {}\n' \
    > "$base/WeeklyHealthReport/BackgroundExport/BackgroundExportDiagnostic.swift"
  printf 'import BackgroundTasks\nimport HealthKit\nimport UIKit\nstruct Platform { let session = "no transport" }\n' \
    > "$base/WeeklyHealthReport/BackgroundExport/BackgroundExportPlatform.swift"
  printf 'import Foundation\nstruct Helper {}\n' > "$base/WeeklyHealthReport/BackgroundExport/Nested/Helper.swift"
  printf 'import Foundation\nimport Network\nlet monitor = NWPathMonitor()\n' > "$base/WeeklyHealthReport/BackgroundExport/ExportNetworkPathMonitor.swift"
  printf 'import SwiftUI\nstruct BackgroundExportDiagnosticsView: View { var body: some View { Text("Shared nothing") } }\n' \
    > "$base/WeeklyHealthReport/Views/BackgroundExportDiagnosticsView.swift"
  mkdir -p "$base/WeeklyHealthReport/GoogleDrive"
  printf '#if DEBUG\nimport BackgroundExportFileQueue\nfinal class SyntheticTransferCheck { let q = FileExportQueueStore(d) }\n#endif\n' \
    > "$base/WeeklyHealthReport/GoogleDrive/SyntheticTransferCheck.swift"
  printf '#if DEBUG\nstruct SyntheticTransferCheckView {}\n#endif\n' > "$base/WeeklyHealthReport/Views/SyntheticTransferCheckView.swift"
  printf 'func cancel() async { await coordinator.requestCancellation(operationToken: token) }\n' \
    > "$base/WeeklyHealthReport/GoogleDrive/Cancel.swift"
  if ! CHECK_APP_BOUNDARIES_ROOT="$base" CHECK_APP_BOUNDARIES_SKIP_SELF_TEST=1 bash "$script_path" >/dev/null 2>&1; then
    echo "check-app-boundaries self-test: the baseline fixture must pass" >&2; status=1
  fi
  for fixture in network_import drive_import oauth_import appauth_testable nested_import url_session url_request \
    drive_api session_controller export_coordinator appauth_session open_food_facts open_router \
    share_link pasteboard activity_controller full_page coordinator_healthkit coordinator_uikit \
    coordinator_background_tasks coordinator_attribute tokenless_cancel tokenless_cancel_spaced \
    background_coordinator file_queue transfer_adapter file_queue_import monitor_connection monitor_drive_import \
    monitor_session route_named_elsewhere route_not_debug; do
    cp -R "$base" "$scratch/$fixture"
    local app="$scratch/$fixture/WeeklyHealthReport"
    local platform="$app/BackgroundExport/BackgroundExportPlatform.swift"
    local view="$app/Views/BackgroundExportDiagnosticsView.swift"
    local coord="$app/BackgroundExport/BackgroundExportDiagnostic.swift"
    case "$fixture" in
      network_import) printf 'import Network\n' >> "$platform" ;;
      drive_import) printf 'import DriveExportKit\n' >> "$platform" ;;
      oauth_import) printf '@_implementationOnly import DriveExportOAuth\n' >> "$platform" ;;
      appauth_testable) printf '@testable import class AppAuth.OIDAuthState\n' >> "$platform" ;;
      nested_import) printf 'import Network\n' >> "$app/BackgroundExport/Nested/Helper.swift" ;;
      url_session) printf 'let session = URLSession.shared\n' >> "$platform" ;;
      url_request) printf 'let request: URLRequest? = nil\n' >> "$platform" ;;
      drive_api) printf 'let api = DailyDriveAPI()\n' >> "$platform" ;;
      session_controller) printf 'weak var controller: DailyDriveSessionController?\n' >> "$platform" ;;
      export_coordinator) printf 'let coordinator: DailyDriveExportCoordinator? = nil\n' >> "$platform" ;;
      appauth_session) printf 'let session: AppAuthDriveSession? = nil\n' >> "$platform" ;;
      open_food_facts) printf 'let lookup: OpenFoodFactsLookup? = nil\n' >> "$platform" ;;
      open_router) printf 'let provider: OpenRouterFoodProvider? = nil\n' >> "$platform" ;;
      share_link) printf 'let share = ShareLink(item: "x")\n' >> "$view" ;;
      pasteboard) printf 'func copy() { UIPasteboard.general.string = "x" }\n' >> "$view" ;;
      activity_controller) printf 'let sheet = UIActivityViewController(activityItems: [], applicationActivities: nil)\n' >> "$view" ;;
      full_page) printf 'func register() { FullPageSceneRegistry.shared.refresh() }\n' >> "$view" ;;
      coordinator_healthkit) printf 'import HealthKit\n' >> "$coord" ;;
      coordinator_uikit) printf 'import UIKit\n' >> "$coord" ;;
      coordinator_background_tasks) printf 'import BackgroundTasks\n' >> "$coord" ;;
      coordinator_attribute) printf '@preconcurrency import SwiftUI\n' >> "$coord" ;;
      tokenless_cancel) printf 'func cancelAll() async { await coordinator.requestCancellation() }\n' \
        >> "$app/GoogleDrive/Cancel.swift" ;;
      tokenless_cancel_spaced) printf 'Task { await coordinator.requestCancellation( ) }\n' >> "$app/Models/Model.swift" ;;
      background_coordinator) printf 'let run = BackgroundExportCoordinator(dependencies)\n' >> "$app/GoogleDrive/Cancel.swift" ;;
      file_queue) printf 'let queue = FileExportQueueStore(directory: url, hashing: h, protection: p)\n' >> "$app/GoogleDrive/Cancel.swift" ;;
      transfer_adapter) printf 'let adapter = DriveExportTransferAdapter(lane: lane)\n' >> "$app/Views/BackgroundExportDiagnosticsView.swift" ;;
      file_queue_import) printf '@preconcurrency import BackgroundExportFileQueue\n' >> "$app/GoogleDrive/Cancel.swift" ;;
      monitor_connection) printf 'let connection: NWConnection? = nil\n' >> "$app/BackgroundExport/ExportNetworkPathMonitor.swift" ;;
      monitor_drive_import) printf 'import DriveExportKit\n' >> "$app/BackgroundExport/ExportNetworkPathMonitor.swift" ;;
      monitor_session) printf 'let session = URLSession.shared\n' >> "$app/BackgroundExport/ExportNetworkPathMonitor.swift" ;;
      route_named_elsewhere) printf 'let check: SyntheticTransferCheck? = nil\n' >> "$app/GoogleDrive/Cancel.swift" ;;
      route_not_debug) printf 'import Foundation\nfinal class SyntheticTransferCheck {}\n' > "$app/GoogleDrive/SyntheticTransferCheck.swift" ;;
    esac
    if CHECK_APP_BOUNDARIES_ROOT="$scratch/$fixture" CHECK_APP_BOUNDARIES_SKIP_SELF_TEST=1 bash "$script_path" >/dev/null 2>&1; then
      echo "check-app-boundaries self-test: the $fixture fixture must fail" >&2; status=1
    fi
  done
  rm -rf "$scratch"
  return "$status"
}

if [[ -z "${CHECK_APP_BOUNDARIES_SKIP_SELF_TEST:-}" ]]; then
  self_test_background_export || exit 1
  echo "Background export boundary self-tests: baseline passes, 32 fixtures fail"
fi

files=()
while IFS= read -r -d '' file; do
  files+=("$file")
done < <(swift_files "$presentation")

if [[ ${#files[@]} -eq 0 ]]; then
  echo "No Swift files found in $presentation" >&2
  exit 1
fi

allowed='^[[:space:]]*(@preconcurrency[[:space:]]+)?import[[:space:]]+Foundation[[:space:]]*(//.*)?$'
unexpected=""
for file in "${files[@]}"; do
  while IFS= read -r line; do
    text="${line#*:}"
    if [[ ! "$text" =~ $allowed ]]; then
      unexpected+="$file:$line"$'\n'
    fi
  done < <(import_lines "$file")
done

if [[ -n "$unexpected" ]]; then
  echo "WeeklyHealthReport/Presentation may import Foundation only:" >&2
  printf '%s' "$unexpected" >&2
  exit 1
fi

model_files=()
while IFS= read -r -d '' file; do
  model_files+=("$file")
done < <(swift_files "$models")

if [[ ${#model_files[@]} -eq 0 ]]; then
  echo "No Swift files found in $models" >&2
  exit 1
fi

denied='^[[:space:]]*(@[A-Za-z_]+[[:space:]]+)*import[[:space:]]+((class|struct|enum|protocol|func|var|let|typealias)[[:space:]]+)?(HealthKit|SwiftUI|UIKit)([.[:space:]]|$)'
forbidden=""
for file in "${model_files[@]}"; do
  while IFS= read -r line; do
    text="${line#*:}"
    if [[ "$text" =~ $denied ]]; then
      forbidden+="$file:$line"$'\n'
    fi
  done < <(import_lines "$file")
done

if [[ -n "$forbidden" ]]; then
  echo "WeeklyHealthReport/Models may not import HealthKit, SwiftUI or UIKit:" >&2
  printf '%s' "$forbidden" >&2
  exit 1
fi

background_export="$repo_root/WeeklyHealthReport/BackgroundExport"
diagnostics_view="$repo_root/WeeklyHealthReport/Views/BackgroundExportDiagnosticsView.swift"
coordinator="$background_export/BackgroundExportDiagnostic.swift"

export_files=()
while IFS= read -r -d '' file; do
  export_files+=("$file")
done < <(swift_files "$background_export")

if [[ ${#export_files[@]} -eq 0 || ! -f "$coordinator" || ! -f "$diagnostics_view" ]]; then
  echo "Background export sources missing under $repo_root/WeeklyHealthReport" >&2
  exit 1
fi

transport_import='^[[:space:]]*(@[A-Za-z_]+[[:space:]]+)*import[[:space:]]+((class|struct|enum|protocol|func|var|let|typealias)[[:space:]]+)?(Network|DriveExportKit|DriveExportOAuth|AppAuth)([.[:space:]]|$)'
transport_names='(^|[^A-Za-z0-9_])(URLSession|URLRequest|DailyDriveAPI|DailyDriveSessionController|DailyDriveExportCoordinator|AppAuthDriveSession|OpenFoodFacts[A-Za-z0-9_]*|OpenRouter[A-Za-z0-9_]*)([^A-Za-z0-9_]|$)'
network_monitor="$background_export/ExportNetworkPathMonitor.swift"
monitor_import='^[[:space:]]*(@[A-Za-z_]+[[:space:]]+)*import[[:space:]]+((class|struct|enum|protocol|func|var|let|typealias)[[:space:]]+)?(DriveExportKit|DriveExportOAuth|AppAuth)([.[:space:]]|$)'
monitor_names='(^|[^A-Za-z0-9_])(URLSession|URLRequest|NWConnection|DailyDriveAPI|DailyDriveSessionController|DailyDriveExportCoordinator|AppAuthDriveSession|OpenFoodFacts[A-Za-z0-9_]*|OpenRouter[A-Za-z0-9_]*)([^A-Za-z0-9_]|$)'
egress=""
for file in "${export_files[@]}"; do
  file_import="$transport_import"
  file_names="$transport_names"
  if [[ "$file" == "$network_monitor" ]]; then
    file_import="$monitor_import"
    file_names="$monitor_names"
  fi
  while IFS= read -r line; do
    text="${line#*:}"
    if [[ "$text" =~ $file_import ]]; then
      egress+="$file:$line"$'\n'
    fi
  done < <(import_lines "$file")
  while IFS= read -r line; do
    egress+="$file:$line"$'\n'
  done < <(grep -nE "$file_names" "$file" || true)
done

if [[ -n "$egress" ]]; then
  echo "WeeklyHealthReport/BackgroundExport may not import or name a transport, Drive or provider type:" >&2
  printf '%s' "$egress" >&2
  exit 1
fi

sharing="$(grep -nE '(^|[^A-Za-z0-9_])(ShareLink|UIPasteboard|UIActivityViewController|FullPageSceneRegistry)([^A-Za-z0-9_]|$)' "$diagnostics_view" || true)"
if [[ -n "$sharing" ]]; then
  echo "BackgroundExportDiagnosticsView may not share, copy or register a Full Page:" >&2
  printf '%s\n' "$sharing" >&2
  exit 1
fi

coordinator_allowed='^[[:space:]]*import[[:space:]]+(Foundation|Combine|BackgroundExportDomain)[[:space:]]*(//.*)?$'
coordinator_unexpected=""
while IFS= read -r line; do
  text="${line#*:}"
  if [[ ! "$text" =~ $coordinator_allowed ]]; then
    coordinator_unexpected+="$coordinator:$line"$'\n'
  fi
done < <(import_lines "$coordinator")

if [[ -n "$coordinator_unexpected" ]]; then
  echo "BackgroundExportDiagnostic.swift may import only Foundation, Combine and BackgroundExportDomain:" >&2
  printf '%s' "$coordinator_unexpected" >&2
  exit 1
fi

app_sources="$repo_root/WeeklyHealthReport"
tokenless_cancel=""
while IFS= read -r -d '' file; do
  while IFS= read -r line; do
    tokenless_cancel+="$file:$line"$'\n'
  done < <(grep -nE '(^|[^A-Za-z0-9_])requestCancellation[[:space:]]*\([[:space:]]*\)' "$file" || true)
done < <(swift_files "$app_sources")

if [[ -n "$tokenless_cancel" ]]; then
  echo "WeeklyHealthReport may not call the tokenless requestCancellation(); pass the operation token:" >&2
  printf '%s' "$tokenless_cancel" >&2
  exit 1
fi

automatic_work=""
while IFS= read -r -d '' file; do
  case "$file" in
    "$app_sources/GoogleDrive/SyntheticTransferCheck.swift"|"$app_sources/Views/SyntheticTransferCheckView.swift") continue ;;
  esac
  while IFS= read -r line; do
    automatic_work+="$file:$line"$'\n'
  done < <(grep -nE '(^|[^A-Za-z0-9_])(BackgroundExportCoordinator|FileExportQueueStore|DriveExportTransferAdapter)[[:space:]]*\(|^[[:space:]]*(@[A-Za-z_]+[[:space:]]+)*import[[:space:]]+BackgroundExportFileQueue([.[:space:]]|$)' "$file" || true)
done < <(swift_files "$app_sources")

if [[ -n "$automatic_work" ]]; then
  echo "WeeklyHealthReport may not build the background coordinator, file queue or transfer adapter outside the Debug route (#560 P2 D10):" >&2
  printf '%s' "$automatic_work" >&2
  exit 1
fi

route_files=("$app_sources/GoogleDrive/SyntheticTransferCheck.swift" "$app_sources/Views/SyntheticTransferCheckView.swift")
route_leaks=""
while IFS= read -r -d '' file; do
  [[ "$file" == "${route_files[0]}" || "$file" == "${route_files[1]}" ]] && continue
  while IFS= read -r line; do
    route_leaks+="$file:$line"$'\n'
  done < <(grep -n 'SyntheticTransferCheck' "$file" || true)
done < <(swift_files "$app_sources")
for file in "${route_files[@]}"; do
  [[ -f "$file" ]] || continue
  first="$(grep -v '^[[:space:]]*$' "$file" | head -n 1)"
  last="$(grep -v '^[[:space:]]*$' "$file" | tail -n 1)"
  if [[ "$first" != "#if DEBUG" || "$last" != "#endif" ]]; then
    route_leaks+="$file: must be wholly inside #if DEBUG"$'\n'
  fi
done
if [[ -n "$route_leaks" ]]; then
  echo "The Debug synthetic transfer route must stay in its two #if DEBUG files (#560 P2 D15):" >&2
  printf '%s' "$route_leaks" >&2
  exit 1
fi

echo "App presentation boundary: ${#files[@]} files import Foundation only"
echo "App model boundary: ${#model_files[@]} files import no HealthKit, SwiftUI or UIKit"
echo "Background export boundary: ${#export_files[@]} files name no transport; the diagnostics screen shares nothing; the coordinator imports Foundation, Combine and BackgroundExportDomain only"
echo "Drive cancellation boundary: no app file calls the tokenless requestCancellation()"
echo "Automatic work boundary: no app file outside the Debug route builds the background coordinator, file queue or transfer adapter"
echo "Debug route boundary: the synthetic transfer route stays in its two #if DEBUG files"
