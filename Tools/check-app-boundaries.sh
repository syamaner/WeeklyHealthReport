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
# - No automatic work outside one production composition (#560 P2 D10, relaxed by P3 D3,
#   docs/background-export-v1-p3.md): under WeeklyHealthReport, constructing
#   `BackgroundExportCoordinator`, `FileExportQueueStore` or `DriveExportTransferAdapter`, and
#   `import BackgroundExportFileQueue`, appear only in the two Debug synthetic route files
#   (GoogleDrive/SyntheticTransferCheck.swift and Views/SyntheticTransferCheckView.swift) and in
#   GoogleDrive/AutomaticExportComposition.swift, which constructs each of the three at most once.
# - The automatic export offer is set only in the app target (#560 P3 D1, #587): its Debug
#   configuration sets the offer build setting to exactly NO and its Release configuration to
#   exactly YES, so every Release archive from main offers it and Debug and CI builds do not; no other
#   build configuration, xcconfig, example, scheme, workflow or script assigns it (prose under
#   docs/ and Tools/*/README.md excepted); no workflow, CI script or Tools shell script names the
#   xcconfig environment override or the xcconfig command-line flag; Info.plist's
#   WHRAutomaticExportOffered is exactly the build setting; BackgroundExport/AutomaticExportOffer.swift
#   has no static var and reads no process arguments or environment; only the Debug UI fixture
#   (GoogleDrive/AutomaticExportUITestFixture.swift) constructs an offered value, it is wholly
#   inside `#if DEBUG` and names no Drive adapter, services or API type; and the fixture's launch
#   argument is read at most once, in WeeklyHealthReportApp.swift, inside `#if DEBUG`.
# - Alerts stay local (docs/export-reliability.md 5.2): under WeeklyHealthReport only
#   BackgroundExport/ExportAlerts.swift imports UserNotifications, and no file registers for
#   remote notifications.
# - The Debug route is contained (#560 P2 D15): no other file under WeeklyHealthReport names
#   `SyntheticTransferCheck`, and both route files are wholly inside `#if DEBUG`.
# Every rule has fixture self-tests, run before the real tree (set
# CHECK_APP_BOUNDARIES_ROOT to check another tree; the self-tests use it).
set -euo pipefail

script_path="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
repo_root="${CHECK_APP_BOUNDARIES_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
presentation="$repo_root/WeeklyHealthReport/Presentation"
models="$repo_root/WeeklyHealthReport/Models"

# Have grep read every file as text. Otherwise a file holding a NUL byte gives "Binary file matches" in place
# of its lines (on stderr with GNU grep), which would hide a violation (#648).
grep() {
  command grep -a "$@"
}

swift_files() {
  find "$1" -type f -name '*.swift' -print0 | sort -z
}

import_lines() {
  grep -nE '^[[:space:]]*(@[A-Za-z_]+[[:space:]]+)*import[[:space:]]' "$1" || true
}

# Fixture self-tests for the background export rules: a clean baseline must pass and each
# fixture must fail. They run once, against scratch trees, before the real tree is checked.
self_test_background_export() {
  local scratch base fixture status=0 count=0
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
  # The P3 offer gate baseline: app-target Debug set to NO and Release to YES (#587), the plist key, the offer
  # type, the app entry with its one Debug read site, the composition and the UI fixture, and
  # prose that may mention the setting.
  mkdir -p "$base/WeeklyHealthReport.xcodeproj" "$base/Config" "$base/.github/workflows" "$base/.github/scripts" \
    "$base/Tools/Interop" "$base/docs/nested"
  {
    printf '\t\tC1 /* Debug */ = {\n\t\t\tisa = XCBuildConfiguration;\n\t\t\tbuildSettings = {\n'
    printf '\t\t\t\tINFOPLIST_FILE = WeeklyHealthReport/Info.plist;\n\t\t\t\t%s = NO;\n\t\t\t};\n\t\t\tname = Debug;\n\t\t};\n' "$offer_setting"
    printf '\t\tC2 /* Release */ = {\n\t\t\tisa = XCBuildConfiguration;\n\t\t\tbuildSettings = {\n'
    printf '\t\t\t\tINFOPLIST_FILE = WeeklyHealthReport/Info.plist;\n\t\t\t\t%s = YES;\n\t\t\t};\n\t\t\tname = Release;\n\t\t};\n' "$offer_setting"
    printf '\t\tC3 /* Debug */ = {\n\t\t\tisa = XCBuildConfiguration;\n\t\t\tbuildSettings = {\n'
    printf '\t\t\t\tGENERATE_INFOPLIST_FILE = YES;\n\t\t\t};\n\t\t\tname = Debug;\n\t\t};\n'
  } > "$base/WeeklyHealthReport.xcodeproj/project.pbxproj"
  printf '<dict>\n\t<key>%s</key>\n\t<string>$(%s)</string>\n</dict>\n' "$offer_key" "$offer_setting" \
    > "$base/WeeklyHealthReport/Info.plist"
  printf 'import Foundation\nstruct AutomaticExportOffer {\n    static let infoPlistKey = "k"\n    let isOffered: Bool\n}\n' \
    > "$base/WeeklyHealthReport/BackgroundExport/AutomaticExportOffer.swift"
  printf 'struct App {\n    init() {\n        #if DEBUG\n        let fixture = CommandLine.arguments.contains("%s")\n        #endif\n    }\n}\n' \
    "$fixture_argument" > "$base/WeeklyHealthReport/WeeklyHealthReportApp.swift"
  printf 'import BackgroundExportFileQueue\nlet queue = FileExportQueueStore(directory: d)\nlet c = BackgroundExportCoordinator(x)\nlet a = DriveExportTransferAdapter(lane: l)\n' \
    > "$base/WeeklyHealthReport/GoogleDrive/AutomaticExportComposition.swift"
  printf '#if DEBUG\nlet offer = AutomaticExportOffer(isOffered: true)\n#endif\n' \
    > "$base/WeeklyHealthReport/GoogleDrive/AutomaticExportUITestFixture.swift"
  printf '#include? "Signing.local.xcconfig"\n' > "$base/Config/Signing.xcconfig"
  printf 'steps:\n  - run: xcodebuild test CODE_SIGNING_ALLOWED=NO\n' > "$base/.github/workflows/ci.yml"
  printf 'print("classifier")\n' > "$base/.github/scripts/ci.py"
  printf '#!/usr/bin/env bash\nxcodebuild build\n' > "$base/Tools/build.sh"
  printf 'Build with %s=YES and %s Tools/Interop/sim.xcconfig.\n' "$offer_setting" "$xcconfig_flag" \
    > "$base/Tools/Interop/README.md"
  printf 'The gate sets %s = NO; P4 passes %s=YES, %s or %s.\n' "$offer_setting" "$offer_setting" \
    "$xcconfig_env" "$xcconfig_flag" > "$base/docs/nested/gate.md"
  if ! CHECK_APP_BOUNDARIES_ROOT="$base" CHECK_APP_BOUNDARIES_SKIP_SELF_TEST=1 bash "$script_path" >/dev/null 2>&1; then
    echo "check-app-boundaries self-test: the baseline fixture must pass" >&2; status=1
  fi
  for fixture in network_import drive_import oauth_import appauth_testable nested_import url_session url_request \
    drive_api session_controller export_coordinator appauth_session open_food_facts open_router \
    share_link pasteboard activity_controller full_page coordinator_healthkit coordinator_uikit \
    coordinator_background_tasks coordinator_attribute tokenless_cancel tokenless_cancel_spaced \
    background_coordinator file_queue transfer_adapter file_queue_import monitor_connection monitor_drive_import \
    monitor_session route_named_elsewhere route_not_debug \
    composition_second_coordinator composition_second_queue composition_second_adapter queue_import_elsewhere \
    offer_yes_debug offer_no_release offer_two_release offer_missing_debug offer_missing_release offer_other_configuration \
    offer_xcconfig offer_example offer_scheme offer_workflow offer_tools_script offer_github_script \
    xcconfig_env_workflow xcconfig_flag_workflow xcconfig_env_ci_script xcconfig_flag_tools_script \
    plist_value_changed plist_key_missing offer_static_var offer_process_info offer_command_line \
    offered_elsewhere fixture_argument_second_site fixture_argument_not_debug fixture_not_debug \
    fixture_names_adapter fixture_names_services fixture_names_api \
    notifications_elsewhere remote_notifications nul_model_import nul_workflow_offer; do
    cp -R "$base" "$scratch/$fixture"
    local app="$scratch/$fixture/WeeklyHealthReport"
    local platform="$app/BackgroundExport/BackgroundExportPlatform.swift"
    local view="$app/Views/BackgroundExportDiagnosticsView.swift"
    local coord="$app/BackgroundExport/BackgroundExportDiagnostic.swift"
    local root="$scratch/$fixture"
    local pbxproj="$root/WeeklyHealthReport.xcodeproj/project.pbxproj"
    case "$fixture" in
      nul_model_import) printf 'let nul = "\0"\nimport HealthKit\n' >> "$app/Models/Model.swift" ;;
      nul_workflow_offer) printf '# \0\n  - run: xcodebuild build %s=YES\n' "$offer_setting" >> "$root/.github/workflows/ci.yml" ;;
      notifications_elsewhere) printf 'import UserNotifications\n' >> "$view" ;;
      remote_notifications) printf 'let r = application.registerForRemoteNotifications()\n' >> "$platform" ;;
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
      composition_second_coordinator) printf 'let d = BackgroundExportCoordinator(y)\n' >> "$app/GoogleDrive/AutomaticExportComposition.swift" ;;
      composition_second_queue) printf 'let r = FileExportQueueStore(directory: e)\n' >> "$app/GoogleDrive/AutomaticExportComposition.swift" ;;
      composition_second_adapter) printf 'let b = DriveExportTransferAdapter(lane: m)\n' >> "$app/GoogleDrive/AutomaticExportComposition.swift" ;;
      queue_import_elsewhere) printf 'import BackgroundExportFileQueue\n' >> "$app/GoogleDrive/AutomaticExportUITestFixture.swift" ;;
      offer_yes_debug) sed -i.bak "1,9s/$offer_setting = NO;/$offer_setting = YES;/" "$pbxproj" ;;
      offer_two_release) sed -i.bak "1,9s/name = Debug;/name = Release;/; 1,9s/$offer_setting = NO;/$offer_setting = YES;/" "$pbxproj" ;;
      offer_no_release) sed -i.bak "10,18s/$offer_setting = YES;/$offer_setting = NO;/" "$pbxproj" ;;
      offer_missing_debug) sed -i.bak "1,9{/$offer_setting = NO;/d;}" "$pbxproj" ;;
      offer_missing_release) sed -i.bak "10,18{/$offer_setting = YES;/d;}" "$pbxproj" ;;
      offer_other_configuration) sed -i.bak "s/GENERATE_INFOPLIST_FILE = YES;/$offer_setting = NO;/" "$pbxproj" ;;
      offer_xcconfig) printf '%s = YES\n' "$offer_setting" >> "$root/Config/Signing.xcconfig" ;;
      offer_example) printf '%s=YES\n' "$offer_setting" > "$root/Config/Signing.local.xcconfig.example" ;;
      offer_scheme) mkdir -p "$root/WeeklyHealthReport.xcodeproj/xcshareddata/xcschemes"
        printf '<BuildableReference value="%s=YES"/>\n' "$offer_setting" \
          > "$root/WeeklyHealthReport.xcodeproj/xcshareddata/xcschemes/App.xcscheme" ;;
      offer_workflow) printf '  - run: xcodebuild build %s=YES\n' "$offer_setting" >> "$root/.github/workflows/ci.yml" ;;
      offer_tools_script) printf 'xcodebuild archive %s=YES\n' "$offer_setting" >> "$root/Tools/build.sh" ;;
      offer_github_script) printf 'args = ["%s=YES"]\n' "$offer_setting" >> "$root/.github/scripts/ci.py" ;;
      xcconfig_env_workflow) printf '    env:\n      %s: offer.xcconfig\n' "$xcconfig_env" >> "$root/.github/workflows/ci.yml" ;;
      xcconfig_flag_workflow) printf '  - run: xcodebuild build %s offer.xcconfig\n' "$xcconfig_flag" >> "$root/.github/workflows/ci.yml" ;;
      xcconfig_env_ci_script) printf 'env = {"%s": "offer.xcconfig"}\n' "$xcconfig_env" >> "$root/.github/scripts/ci.py" ;;
      xcconfig_flag_tools_script) printf 'xcodebuild build %s offer.xcconfig\n' "$xcconfig_flag" >> "$root/Tools/build.sh" ;;
      plist_value_changed) printf '<dict>\n\t<key>%s</key>\n\t<string>YES</string>\n</dict>\n' "$offer_key" > "$app/Info.plist" ;;
      plist_key_missing) printf '<dict>\n</dict>\n' > "$app/Info.plist" ;;
      offer_static_var) printf 'extension AutomaticExportOffer { static var override: Bool? = nil }\n' \
        >> "$app/BackgroundExport/AutomaticExportOffer.swift" ;;
      offer_process_info) printf 'let forced = ProcessInfo.processInfo.environment["OFFER"]\n' \
        >> "$app/BackgroundExport/AutomaticExportOffer.swift" ;;
      offer_command_line) printf 'let forced = CommandLine.arguments.contains("-Offer")\n' \
        >> "$app/BackgroundExport/AutomaticExportOffer.swift" ;;
      offered_elsewhere) printf 'let offer = AutomaticExportOffer(isOffered: true)\n' >> "$app/GoogleDrive/Cancel.swift" ;;
      fixture_argument_second_site) printf '#if DEBUG\nlet again = CommandLine.arguments.contains("%s")\n#endif\n' \
        "$fixture_argument" >> "$app/Models/Model.swift" ;;
      fixture_argument_not_debug) printf 'let early = CommandLine.arguments.contains("%s")\n' \
        "$fixture_argument" > "$app/WeeklyHealthReportApp.swift" ;;
      fixture_not_debug) printf 'let offer = AutomaticExportOffer(isOffered: true)\n' > "$app/GoogleDrive/AutomaticExportUITestFixture.swift" ;;
      fixture_names_adapter) sed -i.bak 's/^#endif$/let a: DriveExportTransferAdapter? = nil\
#endif/' "$app/GoogleDrive/AutomaticExportUITestFixture.swift" ;;
      fixture_names_services) sed -i.bak 's/^#endif$/let s: DailyDriveServices? = nil\
#endif/' "$app/GoogleDrive/AutomaticExportUITestFixture.swift" ;;
      fixture_names_api) sed -i.bak 's/^#endif$/let s: DailyDriveAPI? = nil\
#endif/' "$app/GoogleDrive/AutomaticExportUITestFixture.swift" ;;
    esac
    find "$scratch/$fixture" -name '*.bak' -delete
    if CHECK_APP_BOUNDARIES_ROOT="$scratch/$fixture" CHECK_APP_BOUNDARIES_SKIP_SELF_TEST=1 bash "$script_path" >/dev/null 2>&1; then
      echo "check-app-boundaries self-test: the $fixture fixture must fail" >&2; status=1
    fi
    count=$((count + 1))
  done
  rm -rf "$scratch"
  fixture_count="$count"
  return "$status"
}

# Built from pieces so this script never itself contains an assignment of the offer setting or
# an xcconfig override, which its own rules forbid in Tools/ scripts.
offer_setting="WHR_AUTOMATIC_EXPORT""_OFFER"
offer_key="WHRAutomaticExport""Offered"
xcconfig_env="XCODE_XCCONFIG""_FILE"
xcconfig_flag="-xc""config"
fixture_argument="-AutomaticExport""UITestFixture"

if [[ -z "${CHECK_APP_BOUNDARIES_SKIP_SELF_TEST:-}" ]]; then
  fixture_count=0
  self_test_background_export || exit 1
  echo "Background export boundary self-tests: baseline passes, $fixture_count fixtures fail"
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

alert_leaks=""
while IFS= read -r -d '' file; do
  pattern='(^|[^A-Za-z0-9_])registerForRemoteNotifications'
  if [[ "$file" != "$app_sources/BackgroundExport/ExportAlerts.swift" ]]; then
    pattern+='|^[[:space:]]*(@[A-Za-z_]+[[:space:]]+)*import[[:space:]]+UserNotifications'
  fi
  while IFS= read -r line; do
    alert_leaks+="$file:$line"$'\n'
  done < <(grep -nE "$pattern" "$file" || true)
done < <(swift_files "$app_sources")

if [[ -n "$alert_leaks" ]]; then
  echo "Only BackgroundExport/ExportAlerts.swift may import UserNotifications, and nothing may register for remote notifications:" >&2
  printf '%s' "$alert_leaks" >&2
  exit 1
fi

composition_file="$app_sources/GoogleDrive/AutomaticExportComposition.swift"
automatic_work=""
while IFS= read -r -d '' file; do
  case "$file" in
    "$app_sources/GoogleDrive/SyntheticTransferCheck.swift"|"$app_sources/Views/SyntheticTransferCheckView.swift") continue ;;
    "$composition_file") continue ;;
  esac
  while IFS= read -r line; do
    automatic_work+="$file:$line"$'\n'
  done < <(grep -nE '(^|[^A-Za-z0-9_])(BackgroundExportCoordinator|FileExportQueueStore|DriveExportTransferAdapter)[[:space:]]*\(|^[[:space:]]*(@[A-Za-z_]+[[:space:]]+)*import[[:space:]]+BackgroundExportFileQueue([.[:space:]]|$)' "$file" || true)
done < <(swift_files "$app_sources")
if [[ -f "$composition_file" ]]; then
  for constructor in BackgroundExportCoordinator FileExportQueueStore DriveExportTransferAdapter; do
    constructed="$(grep -cE "(^|[^A-Za-z0-9_])$constructor[[:space:]]*\\(" "$composition_file" || true)"
    if [[ "$constructed" -gt 1 ]]; then
      automatic_work+="$composition_file: constructs $constructor $constructed times; at most once (#560 P3 D3)"$'\n'
    fi
  done
fi

if [[ -n "$automatic_work" ]]; then
  echo "WeeklyHealthReport may build the background coordinator, file queue or transfer adapter only in the Debug route and, once each, in GoogleDrive/AutomaticExportComposition.swift (#560 P2 D10, P3 D3):" >&2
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
  # `sed -n 1p` reads to the end. `head -n 1` can close the pipe while grep still writes, which
  # ends the script through pipefail; Linux hit this at random (#648).
  first="$(grep -v '^[[:space:]]*$' "$file" | sed -n 1p)"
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

# The automatic export offer (#560 P3 D1, docs/background-export-v1-p3.md).
offer_leaks=""
pbxproj="$repo_root/WeeklyHealthReport.xcodeproj/project.pbxproj"
if [[ ! -f "$pbxproj" ]]; then
  offer_leaks+="$pbxproj: missing"$'\n'
else
  # Each XCBuildConfiguration block, by its `name`: app-target blocks (the app's Info.plist) must
  # set the offer exactly once, to NO in Debug and YES in Release (#587); no other block may
  # mention it.
  offer_leaks+="$(awk -v setting="$offer_setting" -v file="$pbxproj" '
    /isa = XCBuildConfiguration;/ { inside = 1; app = 0; offers = 0; value = ""; first = NR; next }
    inside && /INFOPLIST_FILE = WeeklyHealthReport\/Info.plist;/ { app = 1 }
    inside && index($0, setting " =") {
      offers++
      if ($0 ~ ("^[[:space:]]*" setting " = NO;[[:space:]]*$")) value = "NO"
      else if ($0 ~ ("^[[:space:]]*" setting " = YES;[[:space:]]*$")) value = "YES"
      else value = "other"
    }
    inside && /^[[:space:]]*name = [A-Za-z]+;/ {
      inside = 0
      name = $0; sub(/^[[:space:]]*name = /, "", name); sub(/;.*$/, "", name)
      expected = name == "Release" ? "YES" : "NO"
      if (app) {
        apps++
        names[name]++
        if (offers != 1 || value != expected) printf "%s:%d: app-target %s configuration must set %s = %s exactly once\n", file, first, name, setting, expected
      } else if (offers > 0) {
        printf "%s:%d: only the app-target configurations may set %s\n", file, first, setting
      }
    }
    END {
      if (apps != 2) printf "%s: expected 2 app-target configurations, found %d\n", file, apps
      if (names["Debug"] != 1 || names["Release"] != 1) printf "%s: expected one Debug and one Release app-target configuration\n", file
    }
  ' "$pbxproj")"
  [[ -n "$offer_leaks" ]] && offer_leaks+=$'\n'
fi

# Every other file in the tree (checked in or new, ignored files excluded in a git checkout).
tree_files() {
  if git -C "$repo_root" rev-parse --show-toplevel >/dev/null 2>&1 \
    && [[ "$(cd "$(git -C "$repo_root" rev-parse --show-toplevel)" && pwd -P)" == "$(cd "$repo_root" && pwd -P)" ]]; then
    git -C "$repo_root" ls-files -z --cached --others --exclude-standard
  else
    local path
    while IFS= read -r -d '' path; do
      printf '%s\0' "${path#./}"
    done < <(cd "$repo_root" && find . -type d -name .git -prune -o -type f -print0)
  fi
}
while IFS= read -r -d '' relative; do
  [[ -f "$repo_root/$relative" ]] || continue
  case "$relative" in
    WeeklyHealthReport.xcodeproj/project.pbxproj) continue ;;
    docs/*.md|Tools/*/README.md) continue ;;
  esac
  while IFS= read -r line; do
    offer_leaks+="$relative:$line"$'\n'
  done < <(grep -nE "$offer_setting[[:space:]]*=" "$repo_root/$relative" 2>/dev/null || true)
  case "$relative" in
    .github/workflows/*|.github/scripts/*|Tools/*.sh|Tools/*/*.sh|Tools/*/*/*.sh)
      while IFS= read -r line; do
        offer_leaks+="$relative:$line"$'\n'
      done < <(grep -nE -e "$xcconfig_env|(^|[^A-Za-z0-9_])$xcconfig_flag([^A-Za-z0-9_]|$)" "$repo_root/$relative" 2>/dev/null || true)
      ;;
  esac
done < <(tree_files)

plist="$app_sources/Info.plist"
plist_value="$(grep -A1 "<key>$offer_key</key>" "$plist" 2>/dev/null | sed -n 2p | tr -d '[:space:]' || true)"
if [[ "$plist_value" != "<string>\$($offer_setting)</string>" ]]; then
  offer_leaks+="$plist: $offer_key must be exactly \$($offer_setting)"$'\n'
fi

offer_type="$app_sources/BackgroundExport/AutomaticExportOffer.swift"
if [[ ! -f "$offer_type" ]]; then
  offer_leaks+="$offer_type: missing"$'\n'
else
  while IFS= read -r line; do
    offer_leaks+="$offer_type:$line"$'\n'
  done < <(grep -nE '(^|[^A-Za-z0-9_])(static|class)[[:space:]]+(var|func[[:space:]]+set)|(^|[^A-Za-z0-9_])(ProcessInfo|CommandLine|getenv)([^A-Za-z0-9_]|$)' "$offer_type" || true)
fi

ui_fixture="$app_sources/GoogleDrive/AutomaticExportUITestFixture.swift"
app_entry="$app_sources/WeeklyHealthReport""App.swift"
while IFS= read -r -d '' file; do
  [[ "$file" == "$ui_fixture" ]] && continue
  while IFS= read -r line; do
    offer_leaks+="$file:$line: only the Debug UI fixture may construct an offered value"$'\n'
  done < <(grep -nE 'AutomaticExportOffer[[:space:]]*\([[:space:]]*isOffered:[[:space:]]*true' "$file" || true)
  [[ "$file" == "$app_entry" ]] && continue
  while IFS= read -r line; do
    offer_leaks+="$file:$line: the UI fixture argument is read only in WeeklyHealthReportApp.swift"$'\n'
  done < <(grep -nF -e "$fixture_argument" "$file" || true)
done < <(swift_files "$app_sources")
if [[ -f "$app_entry" ]]; then
  argument_sites="$(grep -cF -e "$fixture_argument" "$app_entry" || true)"
  if [[ "$argument_sites" -gt 1 ]]; then
    offer_leaks+="$app_entry: reads the UI fixture argument $argument_sites times; at most once"$'\n'
  fi
  # Each line naming the argument must sit inside an `#if DEBUG` block.
  while IFS= read -r line; do
    offer_leaks+="$app_entry:$line"$'\n'
  done < <(awk -v argument="$fixture_argument" '
    /^[[:space:]]*#if[[:space:]]/ { depth++; debug[depth] = ($0 ~ /^[[:space:]]*#if[[:space:]]+DEBUG[[:space:]]*$/); next }
    /^[[:space:]]*#endif/ { if (depth > 0) depth--; next }
    index($0, argument) {
      inside = 0
      for (i = 1; i <= depth; i++) if (debug[i]) inside = 1
      if (!inside) printf "%d: the UI fixture argument is read outside #if DEBUG\n", NR
    }
  ' "$app_entry")
fi
if [[ -f "$ui_fixture" ]]; then
  first="$(grep -v '^[[:space:]]*$' "$ui_fixture" | sed -n 1p)"
  last="$(grep -v '^[[:space:]]*$' "$ui_fixture" | tail -n 1)"
  if [[ "$first" != "#if DEBUG" || "$last" != "#endif" ]]; then
    offer_leaks+="$ui_fixture: must be wholly inside #if DEBUG"$'\n'
  fi
  while IFS= read -r line; do
    offer_leaks+="$ui_fixture:$line"$'\n'
  done < <(grep -nE '(^|[^A-Za-z0-9_])(DriveExportTransferAdapter|DailyDriveServices|DailyDriveAPI)([^A-Za-z0-9_]|$)' "$ui_fixture" || true)
fi

if [[ -n "$offer_leaks" ]]; then
  echo "The automatic export offer must stay off in every checked-in file (#560 P3 D1):" >&2
  printf '%s' "$offer_leaks" >&2
  exit 1
fi

echo "App presentation boundary: ${#files[@]} files import Foundation only"
echo "App model boundary: ${#model_files[@]} files import no HealthKit, SwiftUI or UIKit"
echo "Background export boundary: ${#export_files[@]} files name no transport; the diagnostics screen shares nothing; the coordinator imports Foundation, Combine and BackgroundExportDomain only"
echo "Drive cancellation boundary: no app file calls the tokenless requestCancellation()"
echo "Automatic work boundary: only the Debug route and the one production composition build the background coordinator, file queue or transfer adapter"
echo "Automatic export offer boundary: the app target sets the offer to NO in Debug and YES in Release, nothing else assigns it or an xcconfig override, and only the Debug fixture is offered"
echo "Debug route boundary: the synthetic transfer route stays in its two #if DEBUG files"
