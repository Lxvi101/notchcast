#!/bin/bash
# The test suite: each harness compiles the shipped sources it guards. See docs/testing.md.

set -uo pipefail

# Absolute: the workers re-enter this script after the cd, where a relative $0 would not resolve.
SELF="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
cd "$(dirname "$0")/.." || exit 1

BIN="${TMPDIR:-/tmp}/notchcast-harness"
mkdir -p "$BIN"

# `--exec` is the worker half: xargs re-enters here once per queued harness.
if [ "${1:-}" = "--exec" ]; then
    shift
    name=$1 opt=$2
    shift 2
    : > "$BIN/$name.running"
    trap 'rm -f "$BIN/$name.running" "$BIN/$name.time"' EXIT
    fail() {
        printf '\033[31mFAIL\033[0m  %-25s %s\n' "$name" "$1"
        : > "$BIN/$name.failed"
        exit 0
    }
    TIMEFORMAT=%1R
    if ! compiled=$( { time swiftc -swift-version 6 "$opt" "$@" "Tests/$name.swift" -o "$BIN/$name" > "$BIN/$name.log" 2>&1; } 2>&1 ); then
        fail "did not compile"
    fi
    { time "$BIN/$name" > "$BIN/$name.log" 2>&1; } 2> "$BIN/$name.time" &
    pid=$!
    # macOS ships no `timeout`, so the worker polls; a wedged harness must fail, not stall.
    ticks=0
    while kill -0 "$pid" 2>/dev/null; do
        if [ "$ticks" -ge $((NOTCHCAST_TEST_TIMEOUT * 5)) ]; then
            { pkill -KILL -P "$pid"; kill -KILL "$pid"; wait "$pid"; } 2>/dev/null
            printf '\n[run-tests] killed after %ss without finishing\n' "$NOTCHCAST_TEST_TIMEOUT" >> "$BIN/$name.log"
            fail "timed out after ${NOTCHCAST_TEST_TIMEOUT}s"
        fi
        ticks=$((ticks + 1))
        sleep 0.2
    done
    wait "$pid"
    status=$?
    took=$(< "$BIN/$name.time")
    if [ "$status" -gt 128 ]; then fail "crashed (signal $((status - 128))) after ${took}s"; fi
    if [ "$status" -ne 0 ]; then fail "assertion failed after ${took}s"; fi
    printf '\033[32mok\033[0m    %-25s %5ss  \033[2m(compile %ss)\033[0m\n' "$name" "$took" "$compiled"
    exit 0
fi

failed=()
ran=0
only="${1:-}"

# `--index` feeds harness compile commands to .compile, as xcodebuild never compiles Tests/.
emit_db=0
DB="${TMPDIR:-/tmp}/notchcast-compile-db.json"
if [ "$only" = "--index" ]; then
    emit_db=1
    only=""
    printf '[' > "$DB"
fi

QUEUE="$BIN/queue"
# `--index` queues nothing, so it must never reset the state of a suite already running.
if [ "$emit_db" -eq 0 ]; then
    # Queue, logs and verdicts are shared by path, so a second suite in this $TMPDIR waits its turn.
    if [ -z "${NOTCHCAST_SUITE_LOCKED:-}" ]; then
        export NOTCHCAST_SUITE_LOCKED=1
        lockf -k -t 0 "$BIN/suite.lock" true 2>/dev/null || echo "Waiting for the suite already running…" >&2
        exec lockf -k "$BIN/suite.lock" "$SELF" "$@"
    fi
    : > "$QUEUE"
    rm -f "$BIN"/*.failed "$BIN"/*.running
fi

# `slow` dispatches in the first wave; `index` only claims editor flags for a hand-run harness.
run() {
    local opt=-Onone pri=1 index_only=0
    while :; do
        case "$1" in
            slow)  pri=0; shift;;
            -O)    opt=-O; shift;;
            index) index_only=1; shift;;
            *)     break;;
        esac
    done
    local name=$1
    shift
    if [ -n "$only" ] && [ "$name" != "$only" ]; then return 0; fi
    if [ "$index_only" -eq 1 ] && [ "$emit_db" -eq 0 ]; then return 0; fi
    ran=$((ran + 1))

    # Absolute paths: sourcekit-lsp ignores `directory` for relative arguments and indexes nothing.
    if [ "$emit_db" -eq 1 ]; then
        local sources=()
        for source in "$@" "Tests/$name.swift"; do sources+=("$PWD/$source"); done
        [ "$ran" -gt 1 ] && printf ',' >> "$DB"
        printf '{"directory":"%s","command":"swiftc -swift-version 6 -sdk %s' \
            "$PWD" "$(xcrun --show-sdk-path --sdk macosx)" >> "$DB"
        printf ' %s' "${sources[@]}" >> "$DB"
        # Only `Tests/` files: `.compile` is last-wins, so a shipped source keeps the app's command.
        local claimed=""
        for source in "${sources[@]}"; do
            case "$source" in *"/Tests/"*) claimed="$claimed${claimed:+,}\"$source\"";; esac
        done
        printf '","files":[%s]}' "$claimed" >> "$DB"
        return 0
    fi

    # xargs splits the queue on whitespace, so no harness source path may contain a space.
    printf '%s %s %s %s\n' "$pri" "$name" "$opt" "$*" >> "$QUEUE"
}

L=Notchcast/Features/Launcher/Model
# What a sync source needs from iCloud Sync, for harnesses compiling a whole Service folder.
SYNC="Notchcast/Features/CloudSync/Model/*.swift Notchcast/Features/CloudSync/Service/SyncSource.swift Notchcast/Features/CloudSync/Service/RecordSyncSource.swift Notchcast/Features/Settings/Model/SettingsFileKey.swift Notchcast/DesignSystem/IconTint.swift"
run slow -O FuzzTests      $L/SearchRelevance.swift $L/ScriptRomanization.swift \
                           $L/LauncherMatch.swift $L/EntryNaming.swift $L/LauncherOrder.swift \
                           $L/LauncherRankingStore.swift $L/LauncherSuggestions.swift
FS=Notchcast/Features/FileSearch
FILE_INDEX="$FS/Service/FileIndex.swift $FS/Service/FileIndexSnapshot.swift $FS/Service/FileIndexCrawler.swift"
run FileSearchTests        $FS/Model/*.swift
run FileIndexTests         $FS/Model/*.swift $FILE_INDEX
run FileSearchSessionTests $FS/Model/*.swift $FS/Service/FileSearchSession.swift $FILE_INDEX
run MenuSearchTests        $L/SearchRelevance.swift \
                           Notchcast/Features/MenuSearch/Model/*.swift \
                           Notchcast/Features/MenuSearch/Service/*.swift
run WindowSwitchTests      $L/SearchRelevance.swift \
                           Notchcast/Features/WindowSwitcher/Model/*.swift
run index FileSearchPerformanceTests $FS/Model/*.swift $FILE_INDEX
run RankingTests           $L/SearchRelevance.swift $L/ScriptRomanization.swift \
                           $L/LauncherMatch.swift $L/LauncherRankingStore.swift
run ScopesTests            $L/SearchScopes.swift
run AppNameTests           Notchcast/Platform/AppDisplayName.swift \
                           Notchcast/Platform/BundleLocalization.swift \
                           $L/SearchRelevance.swift
run FavoritesTests         $L/FavoriteSlots.swift
run AppInstallationTests   $L/SearchRelevance.swift $L/ScriptRomanization.swift \
                           $L/LauncherMatch.swift $L/EntryNaming.swift $L/LauncherOrder.swift \
                           $L/LauncherRankingStore.swift $L/LauncherSuggestions.swift $L/SearchScopes.swift \
                           Notchcast/Features/Launcher/Service/AppIndex.swift \
                           Notchcast/Features/Launcher/Service/AppLauncher.swift \
                           Notchcast/Features/Launcher/Service/RunningAppsMonitor.swift \
                           Notchcast/Features/Launcher/Service/FavoritesStore.swift \
                           $FS/Model/FileSearchResult.swift \
                           Notchcast/Features/Launcher/Service/AliasStore.swift \
                           Notchcast/Features/Launcher/Service/VisibilityStore.swift \
                           Notchcast/Features/Launcher/Service/BundleNameCache.swift \
                           Notchcast/Platform/AppDisplayName.swift Notchcast/Platform/BundleLocalization.swift \
                           Notchcast/Platform/SystemLanguages.swift \
                           Notchcast/Platform/Images/FileIconStamp.swift Notchcast/Platform/Memo.swift \
                           Notchcast/Platform/Signposts.swift Notchcast/Platform/NotificationToken.swift \
                           Notchcast/Platform/LocalizedResource.swift \
                           Notchcast/DesignSystem/IconTint.swift
run LauncherFileTests      $L/LauncherFileFormat.swift \
                           Notchcast/Features/Settings/Model/SettingsFileJSON.swift
run LauncherSettingsFileTests \
                           $L/LauncherFileFormat.swift $L/CommandID.swift $L/CommandCatalog.swift \
                           Notchcast/Features/Launcher/Service/LauncherSettingsFile.swift \
                           Notchcast/Features/Launcher/Service/AliasStore.swift \
                           Notchcast/Features/Launcher/Service/VisibilityStore.swift \
                           Notchcast/Features/Settings/SettingsTab.swift \
                           Notchcast/Features/Settings/Model/*.swift \
                           Notchcast/Features/HotKeys/Service/HotKeySettingsFile.swift \
                           Notchcast/Features/HotKeys/Service/KeyShortcut.swift \
                           Notchcast/Features/HotKeys/Model/HotKeyAction.swift \
                           Notchcast/Features/HotKeys/Model/HotKeyBinding.swift \
                           Notchcast/Features/HotKeys/Model/HotKeySpelling.swift \
                           Notchcast/Features/HotKeys/Model/DoubleTapModifier.swift \
                           Notchcast/Features/HotKeys/Model/ModifierKey.swift \
                           Notchcast/Features/HotKeys/Model/HyperKey.swift \
                           Notchcast/Features/HotKeys/Model/HIDKeyMapping.swift \
                           Notchcast/Platform/ASCIIKeyboardLayout.swift \
                           Notchcast/Features/QuickActions/Model/BuiltInQuickAction.swift \
                           Notchcast/Features/Quicklinks/Model/Quicklink.swift \
                           Notchcast/Features/Quicklinks/Model/QuicklinkDestination.swift \
                           Notchcast/Features/SystemActions/Model/SystemAction.swift \
                           Notchcast/Features/WindowManagement/Model/WindowCommand.swift \
                           Notchcast/Features/Snippets/Model/Snippet.swift \
                           Notchcast/Platform/LocalizedResource.swift \
                           Notchcast/DesignSystem/IconTint.swift
run AppleShortcutTests     Notchcast/Features/AppleShortcuts/Model/*.swift
run CalcTests              Notchcast/Features/Calculator/Model/*.swift
run index CalcPerformanceTests Notchcast/Features/Calculator/Model/*.swift
run CalendarTests          Notchcast/Features/Calendar/Model/*.swift \
                           Notchcast/Features/Calendar/UI/EventEditorSession.swift
run ClipboardTests         Notchcast/Features/Clipboard/Model/ClipboardStore.swift \
                           Notchcast/Platform/Images/ImageDerivative.swift \
                           Notchcast/Features/Clipboard/Model/ClipboardFilter.swift \
                           Notchcast/Features/Clipboard/Model/ClipboardFileKind.swift \
                           Notchcast/Features/Clipboard/Model/ColorValue.swift \
                           Notchcast/Features/Clipboard/Model/ColorFormat.swift \
                           Notchcast/Features/Clipboard/Model/ColorSpaces.swift
run ClipboardSyncTests     Notchcast/Features/Clipboard/Service/ClipboardSyncSource.swift \
                           Notchcast/Features/Clipboard/Model/ClipboardStore.swift \
                           Notchcast/Platform/Images/ImageDerivative.swift \
                           Notchcast/Features/Clipboard/Model/ClipboardFilter.swift \
                           Notchcast/Features/Clipboard/Model/ClipboardFileKind.swift \
                           Notchcast/Features/Clipboard/Model/ColorValue.swift \
                           Notchcast/Features/Clipboard/Model/ColorFormat.swift \
                           Notchcast/Features/Clipboard/Model/ColorSpaces.swift $SYNC
run ClipboardCoordinatorTests Notchcast/Features/Clipboard/UI/ClipboardCoordinator.swift \
                           Notchcast/Features/Clipboard/Model/*.swift \
                           Notchcast/Platform/Images/ImageDerivative.swift \
                           Notchcast/Palette/PaletteState.swift Notchcast/Palette/PaletteMode.swift \
                           Notchcast/Palette/HoverArming.swift \
                           Notchcast/Features/Emoji/Model/EmojiCatalog.swift \
                           Notchcast/Features/FileSearch/Model/FileSearchFilter.swift \
                           Notchcast/Features/Quicklinks/Model/Quicklink.swift \
                           Notchcast/Features/Quicklinks/Model/QuicklinkDestination.swift \
                           Notchcast/Features/CustomCommands/Model/CustomCommand.swift
run ClipboardThumbnailTests Notchcast/Features/Clipboard/Model/ClipboardStore.swift \
                           Notchcast/Platform/Images/ImageDerivative.swift \
                           Notchcast/Features/Clipboard/Model/ClipboardFilter.swift \
                           Notchcast/Features/Clipboard/Model/ClipboardFileKind.swift \
                           Notchcast/Features/Clipboard/Model/ColorValue.swift \
                           Notchcast/Features/Clipboard/Model/ColorFormat.swift \
                           Notchcast/Features/Clipboard/Model/ColorSpaces.swift \
                           Notchcast/Platform/ProcessExit.swift \
                           Notchcast/Platform/Images/ImageThumbnail.swift \
                           Notchcast/Platform/Images/ThumbnailCache.swift
# `Q` is the URL detector a drag payload builds its link with, rather than a second one.
Q=Notchcast/Features/Quicklinks/Model/QuicklinkDestination.swift
run ClipboardSearchTests   Notchcast/Features/Clipboard/Model/*.swift Notchcast/Platform/Images/ImageDerivative.swift $Q
run PasteSequenceTests     Notchcast/Features/Clipboard/Model/*.swift Notchcast/Platform/Images/ImageDerivative.swift $Q
run ClipboardTextTests     Notchcast/Features/Clipboard/Model/*.swift Notchcast/Platform/Images/ImageDerivative.swift $Q \
                           Notchcast/Features/Clipboard/Service/ClipboardTextExtractor.swift \
                           Notchcast/Features/Clipboard/Service/ClipboardTextIndexer.swift \
                           Notchcast/Features/Clipboard/Service/ClipboardTextWorker.swift \
                           Notchcast/Platform/ProcessExit.swift
run PasteboardTests        Notchcast/Platform/PasteboardFiles.swift \
                           Notchcast/Features/Clipboard/Model/ClipboardStore.swift \
                           Notchcast/Platform/Images/ImageDerivative.swift \
                           Notchcast/Features/Clipboard/Model/ClipboardFilter.swift \
                           Notchcast/Features/Clipboard/Model/ClipboardFileKind.swift \
                           Notchcast/Features/Clipboard/Model/ColorValue.swift \
                           Notchcast/Features/Clipboard/Model/ColorFormat.swift \
                           Notchcast/Features/Clipboard/Model/ColorSpaces.swift \
                           Notchcast/Features/Clipboard/Service/ClipboardManager.swift \
                           Notchcast/Features/Clipboard/Service/Paster.swift
run index ClipboardFilePerformanceTests \
                           Notchcast/Platform/PasteboardFiles.swift \
                           Notchcast/Features/Clipboard/Model/ClipboardStore.swift \
                           Notchcast/Platform/Images/ImageDerivative.swift \
                           Notchcast/Features/Clipboard/Model/ClipboardFilter.swift \
                           Notchcast/Features/Clipboard/Model/ClipboardFileKind.swift \
                           Notchcast/Features/Clipboard/Model/ColorValue.swift \
                           Notchcast/Features/Clipboard/Model/ColorFormat.swift \
                           Notchcast/Features/Clipboard/Model/ColorSpaces.swift \
                           Notchcast/Features/Clipboard/Service/ClipboardManager.swift
run index ClipboardThumbnailPerformanceTests \
                           Notchcast/Platform/ProcessExit.swift \
                           Notchcast/Platform/Images/ImageThumbnail.swift \
                           Notchcast/Platform/Images/ImageDerivative.swift \
                           Notchcast/Platform/Images/ThumbnailCache.swift
run EmojiTests             Notchcast/Features/Emoji/Model/EmojiCatalog.swift \
                           Notchcast/Features/Emoji/Model/EmojiGridGeometry.swift \
                           Notchcast/Features/Emoji/Model/EmojiData.generated.swift
run EmojiSearchTests       Notchcast/Features/Emoji/Model/EmojiCatalog.swift \
                           Notchcast/Features/Emoji/Model/EmojiData.generated.swift \
                           Notchcast/Features/Emoji/Service/EmojiIndex.swift \
                           Notchcast/Features/Emoji/Service/FrequentEmojiStore.swift \
                           Notchcast/Features/Emoji/Service/PinnedEmojiStore.swift \
                           Notchcast/Features/Launcher/Model/SearchRelevance.swift \
                           Notchcast/Platform/AppPaths.swift Notchcast/Platform/Memo.swift
run index EmojiSearchPerformanceTests \
                           Notchcast/Features/Emoji/Model/EmojiCatalog.swift \
                           Notchcast/Features/Emoji/Model/EmojiData.generated.swift \
                           Notchcast/Features/Emoji/Service/EmojiIndex.swift \
                           Notchcast/Features/Emoji/Service/FrequentEmojiStore.swift \
                           Notchcast/Features/Launcher/Model/SearchRelevance.swift \
                           Notchcast/Platform/AppPaths.swift Notchcast/Platform/Memo.swift
run PaletteSelectionTests  Notchcast/Features/PaletteRowIndex.swift \
                           Notchcast/Features/Emoji/Model/EmojiGridGeometry.swift
run AppearanceTests        Notchcast/Platform/Appearance.swift \
                           Notchcast/DesignSystem/Theme.swift \
                           Notchcast/DesignSystem/InterfaceMetrics.swift \
                           Notchcast/Features/Settings/AppAppearance.swift \
                           Notchcast/Platform/Images/SystemIconTheme.swift \
                           Notchcast/DesignSystem/IconTint.swift
run LanguageTests          Notchcast/Features/Settings/AppLanguage.swift
run LocalizedResourceTests Notchcast/Platform/LocalizedResource.swift
run RelaunchTests          Notchcast/App/AppDelegate.swift Notchcast/Platform/RelaunchRunner.swift
run InterfaceSizeTests     Notchcast/Platform/Appearance.swift \
                           Notchcast/DesignSystem/Theme.swift \
                           Notchcast/Platform/Images/SystemIconTheme.swift \
                           Notchcast/DesignSystem/InterfaceMetrics.swift \
                           Notchcast/Features/Settings/InterfaceSize.swift \
                           Notchcast/Features/Extensions/Model/ExtensionFormMetrics.swift \
                           Notchcast/DesignSystem/IconTint.swift
run PalettePlacementTests  Notchcast/Platform/Appearance.swift \
                           Notchcast/DesignSystem/Theme.swift \
                           Notchcast/Platform/Images/SystemIconTheme.swift \
                           Notchcast/DesignSystem/InterfaceMetrics.swift \
                           Notchcast/Features/Settings/InterfaceSize.swift \
                           Notchcast/Palette/PalettePlacement.swift \
                           Notchcast/DesignSystem/IconTint.swift
run PaletteMenuClickTests  Notchcast/Platform/Appearance.swift \
                           Notchcast/DesignSystem/Theme.swift \
                           Notchcast/Platform/Images/SystemIconTheme.swift \
                           Notchcast/Platform/WindowLevel.swift \
                           Notchcast/Platform/NotificationToken.swift \
                           Notchcast/DesignSystem/Interaction/KeyboardFocus.swift \
                           Notchcast/DesignSystem/Interaction/Motion.swift \
                           Notchcast/DesignSystem/Interaction/AnimatedPanel.swift \
                           Notchcast/Palette/PalettePanel.swift \
                           Notchcast/DesignSystem/IconTint.swift
run FormInputTests         Notchcast/Platform/Appearance.swift \
                           Notchcast/DesignSystem/Theme.swift \
                           Notchcast/Platform/Images/SystemIconTheme.swift \
                           Notchcast/DesignSystem/InterfaceMetrics.swift \
                           Notchcast/DesignSystem/FormTextInput.swift \
                           Notchcast/DesignSystem/FormTextArea.swift \
                           Notchcast/DesignSystem/IconTint.swift
run ScrollRevealTests      Notchcast/DesignSystem/Scrolling/SelectionReveal.swift
run RedactionTests         Notchcast/DesignSystem/RedactedPlaceholder.swift
run KeyboardFocusTests     Notchcast/DesignSystem/Interaction/KeyboardFocus.swift
run CommandEscapeTapTests  Notchcast/Palette/CommandEscapeTap.swift
run PaletteEscapeTests     Notchcast/Palette/PaletteMode.swift \
                           Notchcast/Palette/PaletteEscapeAction.swift \
                           Notchcast/Palette/CommandEscapeTap.swift \
                           Notchcast/Features/Settings/EscapeKeyBehavior.swift \
                           Notchcast/Features/Quicklinks/Model/Quicklink.swift \
                           Notchcast/Features/Quicklinks/Model/QuicklinkDestination.swift \
                           Notchcast/Features/CustomCommands/Model/CustomCommand.swift
run PaletteNavigationTests Notchcast/Palette/PaletteState.swift \
                           Notchcast/Palette/PaletteMode.swift \
                           Notchcast/Palette/HoverArming.swift \
                           Notchcast/Features/Emoji/Model/EmojiCatalog.swift \
                           Notchcast/Features/Clipboard/Model/ClipboardStore.swift \
                           Notchcast/Platform/Images/ImageDerivative.swift \
                           Notchcast/Features/Clipboard/Model/ClipboardFilter.swift \
                           Notchcast/Features/Clipboard/Model/ClipboardFileKind.swift \
                           Notchcast/Features/FileSearch/Model/FileSearchFilter.swift \
                           Notchcast/Features/Clipboard/Model/ColorValue.swift \
                           Notchcast/Features/Clipboard/Model/ColorFormat.swift \
                           Notchcast/Features/Clipboard/Model/ColorSpaces.swift \
                           Notchcast/Features/Quicklinks/Model/Quicklink.swift \
                           Notchcast/Features/Quicklinks/Model/QuicklinkDestination.swift \
                           Notchcast/Features/CustomCommands/Model/CustomCommand.swift
run PaletteFilterTests     Notchcast/Palette/PaletteMode.swift \
                           Notchcast/Palette/PaletteFilterAction.swift \
                           Notchcast/Features/Quicklinks/Model/Quicklink.swift \
                           Notchcast/Features/Quicklinks/Model/QuicklinkDestination.swift \
                           Notchcast/Features/CustomCommands/Model/CustomCommand.swift
run ActionMenuSearchTests  Notchcast/Palette/ActionMenuSearchQuery.swift \
                            Notchcast/Features/Launcher/Model/SearchRelevance.swift
run PaletteShortcutTests   Notchcast/Palette/PaletteShortcut.swift
run ASCIILayoutTests       Notchcast/Platform/ASCIIKeyboardLayout.swift
run PaletteTabTests        Notchcast/Palette/PaletteMode.swift \
                           Notchcast/Palette/PaletteTabAction.swift \
                           Notchcast/Features/Quicklinks/Model/Quicklink.swift \
                           Notchcast/Features/Quicklinks/Model/QuicklinkDestination.swift \
                           Notchcast/Features/CustomCommands/Model/CustomCommand.swift
run CompactBarTests        Notchcast/Features/Launcher/Model/CompactBarSelection.swift \
                           Notchcast/Features/Settings/AppSettingsKey.swift \
                           Notchcast/Features/Settings/Model/*.swift \
                           Notchcast/Features/Launcher/Model/CommandID.swift \
                           Notchcast/Features/HotKeys/Model/HotKeyAction.swift \
                           Notchcast/Features/QuickActions/Model/QuickAction.swift \
                           Notchcast/Features/QuickActions/Model/BuiltInQuickAction.swift \
                           Notchcast/Features/QuickActions/Model/CustomQuickAction.swift \
                           Notchcast/Features/Quicklinks/Model/Quicklink.swift \
                           Notchcast/Features/Quicklinks/Model/QuicklinkDestination.swift \
                           Notchcast/Features/SystemActions/Model/SystemAction.swift \
                           Notchcast/Features/WindowManagement/Model/WindowCommand.swift \
                           Notchcast/Features/Snippets/Model/Snippet.swift \
                           Notchcast/Platform/LocalizedResource.swift \
                           Notchcast/DesignSystem/IconTint.swift
run FallbackTests          Notchcast/Features/Launcher/Model/Fallback.swift \
                           Notchcast/Features/Launcher/Model/CommandID.swift \
                           Notchcast/Features/HotKeys/Model/HotKeyAction.swift \
                           Notchcast/Features/QuickActions/Model/QuickAction.swift \
                           Notchcast/Features/QuickActions/Model/BuiltInQuickAction.swift \
                           Notchcast/Features/QuickActions/Model/CustomQuickAction.swift \
                           Notchcast/Features/Quicklinks/Model/Quicklink.swift \
                           Notchcast/Features/Quicklinks/Model/QuicklinkDestination.swift \
                           Notchcast/Features/SystemActions/Model/SystemAction.swift \
                           Notchcast/Features/WindowManagement/Model/WindowCommand.swift \
                           Notchcast/Features/Snippets/Model/Snippet.swift \
                           Notchcast/Platform/LocalizedResource.swift \
                           Notchcast/DesignSystem/IconTint.swift
run DictionaryTests        Notchcast/Features/Dictionary/Model/DictionaryEntry.swift \
                           Notchcast/Features/Dictionary/Model/DictionaryMarkup.swift
run PortManagerTests       Notchcast/Features/Ports/Model/*.swift
run KeepAwakeTests         Notchcast/Features/KeepAwake/Model/*.swift
run PinnedFoldersTests     Notchcast/Features/PinnedFolders/Model/*.swift
run XNotchFoldersMigrationTests Notchcast/Migrations/XNotchFoldersMigration.swift \
                           Notchcast/Features/PinnedFolders/Model/*.swift
run ColorPickerTests       Notchcast/Features/ColorPicker/Model/*.swift \
                           Notchcast/Features/Clipboard/Model/ColorValue.swift \
                           Notchcast/Features/Clipboard/Model/ColorFormat.swift \
                           Notchcast/Features/Clipboard/Model/ColorSpaces.swift
run MacTubeTests           Notchcast/Features/MacTube/Model/*.swift
run SkillsTests            Notchcast/Features/Skills/Model/*.swift \
                           Notchcast/Features/Skills/Service/InstalledSkillScanner.swift \
                           Notchcast/Features/Skills/Service/AgentPluginScanner.swift \
                           Notchcast/Features/Skills/Service/AgentPackageInspector.swift
run DictationTests         Notchcast/Features/Dictation/Model/DictationModel.swift Notchcast/Features/Dictation/Model/DictationIdleRelease.swift Notchcast/Features/Dictation/Model/DictationLanguage.swift Notchcast/Features/Dictation/Model/DictationTextFormatter.swift
run DictationCueTests      Notchcast/Features/Dictation/Service/DictationCueRunner.swift
run DictationFieldTests    Notchcast/Features/Dictation/Model/DictationModel.swift \
                           Notchcast/Features/Dictation/Model/DictationAudioChunks.swift \
                           Notchcast/Features/Dictation/Model/DictationMode.swift \
                           Notchcast/Features/Dictation/Model/DictationDestination.swift \
                           Notchcast/Features/Dictation/Model/DictationTextFormatter.swift \
                           Notchcast/Features/Dictation/Service/DictationCoordinator.swift \
                           Notchcast/Features/Dictation/Service/DictationInsertionContext.swift \
                           Notchcast/Features/AI/UI/ChatComposerTextView.swift \
                           Notchcast/Features/TextInjection/Service/*.swift \
                           Notchcast/Features/Snippets/Model/*.swift \
                           Notchcast/Platform/AccessibilityText.swift \
                           Notchcast/Platform/PasteboardFiles.swift \
                           Notchcast/Platform/Appearance.swift Notchcast/DesignSystem/Theme.swift \
                           Notchcast/Platform/Images/SystemIconTheme.swift \
                           Notchcast/DesignSystem/IconTint.swift
run DictationVolumeTests   Notchcast/Features/Dictation/Model/DictationVolumeSnapshot.swift \
                           Notchcast/Features/Dictation/Service/DictationAudioDucker.swift \
                           Notchcast/Platform/AppPaths.swift
run index -O DictationPerformanceTests Notchcast/Platform/ProcessExit.swift \
                           Notchcast/Features/Dictation/Model/DictationModel.swift \
                           Notchcast/Features/Dictation/Service/DictationWire.swift \
                           Notchcast/Platform/PipeFraming.swift
run DictationInferenceTests Notchcast/Features/Dictation/Model/DictationAudioChunks.swift \
    Notchcast/Features/Dictation/Service/DictationSpectrum.swift \
    Notchcast/Features/Dictation/Helper/DictationTensor.swift Notchcast/Features/Dictation/Helper/DictationTokenizer.swift \
    Notchcast/Features/Dictation/Helper/DictationMel.swift
run PipeFramingTests      Notchcast/Platform/PipeFraming.swift Notchcast/Platform/ProcessLink.swift \
                           Notchcast/Platform/ProcessExit.swift Notchcast/App/ProcessRole.swift \
                           Notchcast/App/ProcessLink+Role.swift Notchcast/Platform/LaunchedExecutable.swift
run SharedStateMirrorTests Notchcast/App/SharedStateMirror.swift Notchcast/App/ProcessRole.swift \
                           Notchcast/Platform/NotificationToken.swift
run DictationWorkerTests   Notchcast/Features/Dictation/Model/DictationModel.swift \
                           Notchcast/Features/Dictation/Model/DictationIdleRelease.swift \
                           Notchcast/Features/Dictation/Service/DictationWire.swift \
                           Notchcast/Platform/PipeFraming.swift \
                           Notchcast/Features/Dictation/Service/DictationWorker.swift \
                           Notchcast/Features/Dictation/Service/DictationModelStore.swift \
                           Notchcast/Features/Dictation/Service/DictationModelDownloader.swift \
                           Notchcast/Platform/ProcessExit.swift Notchcast/Platform/AppPaths.swift
run HotKeyTests            Notchcast/Features/HotKeys/Model/DoubleTapModifier.swift \
                           Notchcast/Features/HotKeys/Model/ModifierKey.swift \
                           Notchcast/Features/HotKeys/Model/ModifierKeyDetector.swift \
                           Notchcast/Features/HotKeys/Model/DoubleTapDetector.swift \
                           Notchcast/Features/HotKeys/Model/HotKeyBinding.swift \
                           Notchcast/Features/HotKeys/Model/HotKeySpelling.swift \
                           Notchcast/Features/HotKeys/Model/HyperKey.swift \
                           Notchcast/Features/HotKeys/Model/HIDKeyMapping.swift \
                           Notchcast/Platform/ASCIIKeyboardLayout.swift \
                           Notchcast/Features/HotKeys/Service/KeyShortcut.swift \
                           Notchcast/Features/HotKeys/Model/HotKeyAction.swift \
                           Notchcast/Features/QuickActions/Model/QuickAction.swift \
                           Notchcast/Features/QuickActions/Model/BuiltInQuickAction.swift \
                           Notchcast/Features/QuickActions/Model/CustomQuickAction.swift \
                           Notchcast/Features/Launcher/Model/CommandID.swift \
                           Notchcast/Features/Quicklinks/Model/Quicklink.swift \
                           Notchcast/Features/Quicklinks/Model/QuicklinkDestination.swift \
                           Notchcast/Features/SystemActions/Model/SystemAction.swift \
                           Notchcast/Features/WindowManagement/Model/WindowCommand.swift \
                           Notchcast/Features/Snippets/Model/Snippet.swift \
                           Notchcast/Platform/LocalizedResource.swift \
                           Notchcast/DesignSystem/IconTint.swift
run CalloutTests           Notchcast/Platform/Appearance.swift \
                           Notchcast/DesignSystem/Theme.swift \
                           Notchcast/Platform/Images/SystemIconTheme.swift \
                           Notchcast/DesignSystem/InterfaceMetrics.swift \
                           Notchcast/Features/HotKeys/UI/CalloutPlacement.swift \
                           Notchcast/DesignSystem/IconTint.swift
run IconCacheTests         Notchcast/Platform/Appearance.swift \
                           Notchcast/Platform/Images/IconCache.swift \
                           Notchcast/Platform/Images/SystemIconTheme.swift \
                           Notchcast/DesignSystem/IconTint.swift
run EntryIconTests         Notchcast/Platform/Appearance.swift \
                           Notchcast/Platform/Images/IconCache.swift \
                           Notchcast/Platform/Images/SystemIconTheme.swift \
                           Notchcast/Platform/Images/FileIconStamp.swift \
                           Notchcast/DesignSystem/IconTint.swift
run ExtensionIconTests     Notchcast/Platform/Appearance.swift \
                           Notchcast/Platform/AppDisplayName.swift \
                           Notchcast/Platform/Images/IconCache.swift \
                           Notchcast/Platform/Images/SystemIconTheme.swift \
                           Notchcast/Platform/Compression/Zlib.swift \
                           Notchcast/DesignSystem/Theme.swift \
                           Notchcast/DesignSystem/InterfaceMetrics.swift \
                           Notchcast/Features/Extensions/Model/ExtensionBootConfig.swift \
                           Notchcast/Features/Extensions/Model/ExtensionLaunchType.swift \
                           Notchcast/Features/Extensions/Model/ExtensionManifest.swift \
                           Notchcast/Features/Extensions/Model/ExtensionRefreshPolicy.swift \
                           Notchcast/Features/Extensions/Model/ExtensionRefreshState.swift \
                           Notchcast/Features/Extensions/Model/RenderNode.swift \
                           Notchcast/Features/Extensions/Service/ExtensionCatalog.swift \
                           Notchcast/Features/Extensions/Service/ExtensionFetcher.swift \
                           Notchcast/Platform/ProcessExit.swift \
                           Notchcast/Features/Extensions/Service/ExtensionNodeShims.swift \
                           Notchcast/Features/Extensions/Service/ExtensionRuntime.swift \
                           Notchcast/Features/Extensions/Service/ExtensionIconCache.swift \
                           Notchcast/Features/Extensions/UI/ExtensionAnimatedImage.swift \
                           Notchcast/Features/Extensions/UI/ExtensionImage.swift \
                           Notchcast/Features/Clipboard/Model/ColorValue.swift \
                           Notchcast/Features/Clipboard/Model/ColorSpaces.swift \
                           Notchcast/DesignSystem/IconTint.swift
run SystemActionTests      Notchcast/Features/SystemActions/Model/SystemAction.swift \
                           Notchcast/Platform/LocalizedResource.swift \
                           Notchcast/DesignSystem/IconTint.swift
run MicrophoneMuteTests    Notchcast/Features/SystemActions/Service/SystemActionFailure.swift \
                           Notchcast/Features/SystemActions/Service/SystemActionRunner+Microphone.swift
run VolumeTests            Notchcast/Features/SystemActions/Model/VolumeLevel.swift
run WindowCommandTests     Notchcast/Features/WindowManagement/Model/WindowCommand.swift \
                           Notchcast/Features/WindowManagement/Model/WindowCycle.swift \
                           Notchcast/Features/WindowManagement/Model/WindowPlacementEngine.swift \
                           Notchcast/Features/WindowManagement/Model/WindowActionMemory.swift \
                           Notchcast/Platform/LocalizedResource.swift
run WindowPresetTests      Notchcast/Features/WindowManagement/Model/WindowCommand.swift \
                           Notchcast/Features/WindowManagement/Model/WindowShortcutPreset.swift \
                           Notchcast/Features/HotKeys/Model/DoubleTapModifier.swift \
                           Notchcast/Features/HotKeys/Model/ModifierKey.swift \
                           Notchcast/Features/HotKeys/Model/HotKeyBinding.swift \
                           Notchcast/Features/HotKeys/Model/HyperKey.swift \
                           Notchcast/Features/HotKeys/Model/HIDKeyMapping.swift \
                           Notchcast/Platform/ASCIIKeyboardLayout.swift \
                           Notchcast/Features/HotKeys/Service/KeyShortcut.swift \
                           Notchcast/Platform/LocalizedResource.swift
run SpaceGestureTests      Notchcast/Features/WindowManagement/Model/WindowCommand.swift \
                           Notchcast/Features/WindowManagement/Model/SpaceGesture.swift \
                           Notchcast/Platform/LocalizedResource.swift
run WindowLayoutTests      Notchcast/Features/WindowManagement/Model/WindowCommand.swift \
                           Notchcast/Features/WindowManagement/Model/WindowCycle.swift \
                           Notchcast/Features/WindowManagement/Model/WindowPlacementEngine.swift \
                           Notchcast/Features/WindowManagement/Model/WindowLayoutAnchor.swift \
                           Notchcast/Features/WindowManagement/Model/WindowLayoutDisplay.swift \
                           Notchcast/Features/WindowManagement/Model/WindowLayout.swift \
                           Notchcast/Features/WindowManagement/Model/WindowLayoutGeometry.swift \
                           Notchcast/Features/WindowManagement/Model/WindowLayoutPlan.swift \
                           Notchcast/Features/WindowManagement/Model/WindowLayoutStore.swift \
                           Notchcast/Features/WindowManagement/Model/CustomWindowSize.swift \
                           Notchcast/Features/WindowManagement/Model/CustomWindowSizeStore.swift \
                           Notchcast/Platform/LocalizedResource.swift
run DeepLinkTests          Notchcast/Features/DeepLinks/Model/DeepLink.swift \
                           Notchcast/Features/DeepLinks/Model/DeepLinkInput.swift \
                           Notchcast/Features/DeepLinks/Model/DeepLinkConsentPolicy.swift \
                           Notchcast/Features/DeepLinks/Model/DeepLinkSource.swift \
                           Notchcast/Features/DeepLinks/Model/CustomWindowSize+DeepLink.swift \
                           Notchcast/Features/Settings/SettingsTab.swift \
                           Notchcast/Features/Launcher/Model/CommandID.swift \
                           Notchcast/Features/HotKeys/Model/HotKeyAction.swift \
                           Notchcast/Features/HotKeys/Model/HotKeyAction+EntryID.swift \
                           Notchcast/Features/QuickActions/Model/QuickAction.swift \
                           Notchcast/Features/QuickActions/Model/BuiltInQuickAction.swift \
                           Notchcast/Features/QuickActions/Model/CustomQuickAction.swift \
                           Notchcast/Features/Quicklinks/Model/Quicklink.swift \
                           Notchcast/Features/Quicklinks/Model/QuicklinkDestination.swift \
                           Notchcast/Features/SystemActions/Model/SystemAction.swift \
                           Notchcast/Features/CustomCommands/Model/CustomCommand.swift \
                           Notchcast/Features/AppleShortcuts/Model/AppleShortcut.swift \
                           Notchcast/Features/Snippets/Model/Snippet.swift \
                           Notchcast/Features/WindowManagement/Model/WindowCommand.swift \
                           Notchcast/Features/WindowManagement/Model/WindowCycle.swift \
                           Notchcast/Features/WindowManagement/Model/WindowPlacementEngine.swift \
                           Notchcast/Features/WindowManagement/Model/WindowLayoutAnchor.swift \
                           Notchcast/Features/WindowManagement/Model/WindowLayoutDisplay.swift \
                           Notchcast/Features/WindowManagement/Model/WindowLayout.swift \
                           Notchcast/Features/WindowManagement/Model/WindowLayoutGeometry.swift \
                           Notchcast/Features/WindowManagement/Model/RoomLayoutKind.swift \
                           Notchcast/Features/WindowManagement/Model/RoomLayoutEngine.swift \
                           Notchcast/Features/WindowManagement/Model/RoomGrid.swift \
                           Notchcast/Features/WindowManagement/Model/RoomWindow.swift \
                           Notchcast/Features/WindowManagement/Model/Room.swift \
                           Notchcast/Features/WindowManagement/Model/CustomWindowSize.swift \
                           Notchcast/Platform/LocalizedResource.swift \
                           Notchcast/DesignSystem/IconTint.swift
run WindowRoomTests        Notchcast/Features/WindowManagement/Model/WindowCommand.swift \
                           Notchcast/Features/WindowManagement/Model/WindowCycle.swift \
                           Notchcast/Features/WindowManagement/Model/WindowPlacementEngine.swift \
                           Notchcast/Features/WindowManagement/Model/WindowLayoutAnchor.swift \
                           Notchcast/Features/WindowManagement/Model/WindowLayoutDisplay.swift \
                           Notchcast/Features/WindowManagement/Model/WindowLayout.swift \
                           Notchcast/Features/WindowManagement/Model/WindowLayoutGeometry.swift \
                           Notchcast/Features/WindowManagement/Model/WindowLayoutPlan.swift \
                           Notchcast/Features/WindowManagement/Model/RoomLayoutKind.swift \
                           Notchcast/Features/WindowManagement/Model/RoomLayoutEngine.swift \
                           Notchcast/Features/WindowManagement/Model/RoomGrid.swift \
                           Notchcast/Features/WindowManagement/Model/RoomWindow.swift \
                           Notchcast/Features/WindowManagement/Model/Room.swift \
                           Notchcast/Features/WindowManagement/Model/RoomWindowMatcher.swift \
                           Notchcast/Features/WindowManagement/Model/RoomParking.swift \
                           Notchcast/Features/WindowManagement/Model/RoomPlan.swift \
                           Notchcast/Features/WindowManagement/Model/RoomArrangement.swift \
                           Notchcast/Features/WindowManagement/Model/RoomStore.swift \
                           Notchcast/Features/WindowManagement/Model/RoomMinimumSizeStore.swift \
                           Notchcast/Features/WindowManagement/Model/RoomParkingLedger.swift \
                           Notchcast/Platform/LocalizedResource.swift
run WindowFileTests        Notchcast/Features/WindowManagement/Model/WindowCommand.swift \
                           Notchcast/Features/WindowManagement/Model/WindowCycle.swift \
                           Notchcast/Features/WindowManagement/Model/WindowPlacementEngine.swift \
                           Notchcast/Features/WindowManagement/Model/WindowLayoutAnchor.swift \
                           Notchcast/Features/WindowManagement/Model/WindowLayoutDisplay.swift \
                           Notchcast/Features/WindowManagement/Model/WindowLayout.swift \
                           Notchcast/Features/WindowManagement/Model/WindowLayoutGeometry.swift \
                           Notchcast/Features/WindowManagement/Model/CustomWindowSize.swift \
                           Notchcast/Features/WindowManagement/Model/Room.swift \
                           Notchcast/Features/WindowManagement/Model/RoomWindow.swift \
                           Notchcast/Features/WindowManagement/Model/RoomLayoutKind.swift \
                           Notchcast/Features/WindowManagement/Model/RoomGrid.swift \
                           Notchcast/Features/WindowManagement/Model/RoomLayoutEngine.swift \
                           Notchcast/Features/WindowManagement/Model/WindowManagementFileFormat.swift \
                           Notchcast/Features/Settings/Model/SettingsFileJSON.swift \
                           Notchcast/Features/Settings/Model/SettingsFileIdentity.swift \
                           Notchcast/Platform/LocalizedResource.swift
run CustomCommandTests     Notchcast/Platform/PseudoTerminal.swift \
                           Notchcast/Platform/ProcessExit.swift \
                           Notchcast/Features/CustomCommands/Model/CustomCommand.swift \
                           Notchcast/Features/CustomCommands/Model/RaycastScriptImport.swift \
                           Notchcast/Features/CustomCommands/UI/CustomCommandEditorSession.swift \
                           Notchcast/Features/CustomCommands/Service/ShellCommandRunner.swift
run CustomCommandListTests Notchcast/Features/CustomCommands/Model/CustomCommand.swift \
                             Notchcast/Features/CustomCommands/UI/CustomCommandListScreen.swift
run UninstallCoordinatorTests Notchcast/Features/Uninstall/Model/*.swift \
                           Notchcast/Features/Uninstall/UI/UninstallCoordinator.swift
run UninstallTests         Notchcast/Features/Uninstall/Model/UninstallTarget.swift \
                           Notchcast/Features/Uninstall/Model/UninstallSearchRoot.swift \
                           Notchcast/Features/Uninstall/Model/UninstallRules.swift \
                           Notchcast/Features/Uninstall/Model/UninstallProtection.swift \
                           Notchcast/Features/Uninstall/Model/UninstallPlan.swift
run QuicklinkTests         Notchcast/Features/Quicklinks/Model/Quicklink.swift \
                           Notchcast/Features/Quicklinks/Model/QuicklinkDestination.swift \
                           Notchcast/Features/Quicklinks/Model/QuicklinkStore.swift \
                           Notchcast/Features/Quicklinks/Model/QuicklinkArchive.swift \
                           Notchcast/Features/Quicklinks/Model/RaycastQuicklinkImport.swift \
                           Notchcast/Features/Quicklinks/UI/QuicklinkEditorSession.swift
run QuicklinkCoordinatorTests Notchcast/Features/Quicklinks/Model/Quicklink.swift \
                           Notchcast/Features/Quicklinks/Model/QuicklinkDestination.swift \
                           Notchcast/Features/Quicklinks/Model/QuicklinkStore.swift \
                           Notchcast/Features/Quicklinks/Model/QuicklinkArchive.swift \
                           Notchcast/Features/Quicklinks/UI/QuicklinkCoordinator.swift \
                           Notchcast/Features/Quicklinks/UI/QuicklinkEditorSession.swift \
                           Notchcast/Features/Quicklinks/UI/QuicklinkArgumentsAccessory.swift \
                           Notchcast/Features/Snippets/Model/Snippet.swift \
                           Notchcast/Features/Snippets/Model/SnippetTemplateEngine.swift \
                           Notchcast/DesignSystem/IconTint.swift
run slow SnippetsTests     Notchcast/Platform/NotificationToken.swift \
                           Notchcast/Platform/HealthTicker.swift \
                           Notchcast/Platform/AccessibilityText.swift \
                           Notchcast/Features/Snippets/Model/*.swift \
                           Notchcast/Features/Snippets/Service/*.swift $SYNC \
                           Notchcast/Features/Snippets/UI/SnippetEditorSession.swift \
                           Notchcast/Features/Snippets/UI/SnippetArgumentsState.swift \
                           Notchcast/Features/TextInjection/Service/*.swift
run NotesTests             Notchcast/Platform/Signposts.swift \
                           $L/SearchRelevance.swift \
                           Notchcast/Features/Notes/Model/*.swift \
                           Notchcast/Features/Notes/Service/*.swift $SYNC
run NotesEditorTests       Notchcast/Platform/Signposts.swift \
                           Notchcast/Platform/Appearance.swift \
                           Notchcast/DesignSystem/Theme.swift \
                           Notchcast/Platform/Images/SystemIconTheme.swift \
                           Notchcast/DesignSystem/InterfaceMetrics.swift \
                           Notchcast/Platform/NotificationToken.swift \
                           Notchcast/Features/TextInjection/Service/InjectableTextView.swift \
                           Notchcast/Features/Notes/Model/NoteDocument.swift \
                           Notchcast/Features/Notes/Model/NoteTitle.swift \
                           Notchcast/Features/Notes/Model/NoteMarkdown.swift \
                           Notchcast/Features/Notes/Model/NoteMarkdownParser.swift \
                           Notchcast/Features/Notes/Model/NoteInlineScanner.swift \
                           Notchcast/Features/Notes/Model/NoteEditPlan.swift \
                           Notchcast/Features/Notes/Model/NoteEditAction.swift \
                           Notchcast/Features/Notes/Model/NoteFormatting.swift \
                           Notchcast/Features/Notes/Model/NoteMarkdownEditing.swift \
                           Notchcast/Features/Notes/Model/NoteRevealPolicy.swift \
                           Notchcast/Features/Notes/UI/NoteMarkdownTypography.swift \
                           Notchcast/Features/Notes/UI/NoteBlockDecoration.swift \
                           Notchcast/Features/Notes/UI/NoteMarkdownStyler.swift \
                           Notchcast/Features/Notes/UI/NoteMarkdownRenderer.swift \
                           Notchcast/Features/Notes/UI/NoteCheckboxGeometry.swift \
                           Notchcast/Features/Notes/UI/NoteBlockLayoutFragment.swift \
                           Notchcast/Features/Notes/UI/NoteLayoutFragmentProvider.swift \
                           Notchcast/Features/Notes/UI/NoteTextViewEditing.swift \
                           Notchcast/Features/Notes/UI/NoteTextView.swift \
                           Notchcast/Features/Notes/UI/NoteEditorView.swift \
                           Notchcast/DesignSystem/IconTint.swift
run -O index NotesEditorPerformanceTests \
                           Notchcast/Platform/Signposts.swift \
                           Notchcast/Platform/Appearance.swift \
                           Notchcast/DesignSystem/Theme.swift \
                           Notchcast/Platform/Images/SystemIconTheme.swift \
                           Notchcast/DesignSystem/InterfaceMetrics.swift \
                           Notchcast/Platform/NotificationToken.swift \
                           Notchcast/Features/TextInjection/Service/InjectableTextView.swift \
                           Notchcast/Features/Notes/Model/NoteDocument.swift \
                           Notchcast/Features/Notes/Model/NoteTitle.swift \
                           Notchcast/Features/Notes/Model/NoteMarkdown.swift \
                           Notchcast/Features/Notes/Model/NoteMarkdownParser.swift \
                           Notchcast/Features/Notes/Model/NoteInlineScanner.swift \
                           Notchcast/Features/Notes/Model/NoteEditPlan.swift \
                           Notchcast/Features/Notes/Model/NoteEditAction.swift \
                           Notchcast/Features/Notes/Model/NoteFormatting.swift \
                           Notchcast/Features/Notes/Model/NoteMarkdownEditing.swift \
                           Notchcast/Features/Notes/Model/NoteRevealPolicy.swift \
                           Notchcast/Features/Notes/UI/NoteMarkdownTypography.swift \
                           Notchcast/Features/Notes/UI/NoteBlockDecoration.swift \
                           Notchcast/Features/Notes/UI/NoteMarkdownStyler.swift \
                           Notchcast/Features/Notes/UI/NoteMarkdownRenderer.swift \
                           Notchcast/Features/Notes/UI/NoteCheckboxGeometry.swift \
                           Notchcast/Features/Notes/UI/NoteBlockLayoutFragment.swift \
                           Notchcast/Features/Notes/UI/NoteLayoutFragmentProvider.swift \
                           Notchcast/Features/Notes/UI/NoteTextViewEditing.swift \
                           Notchcast/Features/Notes/UI/NoteTextView.swift \
                           Notchcast/Features/Notes/UI/NoteEditorView.swift \
                           Notchcast/DesignSystem/IconTint.swift
run slow -O RaycastTests   Notchcast/Features/Backup/Model/RaycastImportError.swift \
                           Notchcast/Features/Backup/Service/RaycastDecoder.swift \
                           Notchcast/Features/Backup/Service/Scrypt.swift \
                           Notchcast/Platform/Compression/Zlib.swift \
                           Notchcast/Features/Clipboard/Model/RaycastClipboardImport.swift \
                           Notchcast/Features/Clipboard/Model/ClipboardStore.swift \
                           Notchcast/Platform/Images/ImageDerivative.swift \
                           Notchcast/Features/Clipboard/Model/ClipboardFilter.swift \
                           Notchcast/Features/Clipboard/Model/ClipboardFileKind.swift \
                           Notchcast/Features/Clipboard/Model/ColorValue.swift \
                           Notchcast/Features/Clipboard/Model/ColorFormat.swift \
                           Notchcast/Features/Clipboard/Model/ColorSpaces.swift
run CloudSyncTests         Notchcast/Features/CloudSync/Model/*.swift \
                           Notchcast/Features/Settings/Model/SettingsFileKey.swift \
                           Notchcast/DesignSystem/IconTint.swift
run SettingsBackupTests    Notchcast/Features/Settings/AppSettingsKey.swift \
                           Notchcast/Features/Backup/Model/SettingsBackupCoverage.swift
run HyperKeyEngineTests    Notchcast/Features/HotKeys/Model/HyperKeyEngine.swift \
                           Notchcast/Features/HotKeys/Model/PhysicalHyperKeyPress.swift \
                           Notchcast/Features/HotKeys/Model/HyperKey.swift \
                           Notchcast/Features/HotKeys/Model/HIDKeyMapping.swift \
                           Notchcast/Features/HotKeys/Model/ModifierKey.swift \
                           Notchcast/Features/HotKeys/Model/DoubleTapModifier.swift \
                           Notchcast/Features/HotKeys/Model/HotKeyBinding.swift \
                           Notchcast/Features/HotKeys/Service/KeyShortcut.swift \
                           Notchcast/Platform/ASCIIKeyboardLayout.swift
run HyperKeyTests          Notchcast/Features/HotKeys/Model/HIDKeyMapping.swift \
                           Notchcast/Features/HotKeys/Model/HyperKeyConflictPolicy.swift \
                           Notchcast/Features/HotKeys/Service/KeyboardRemapper.swift \
                           Notchcast/Features/HotKeys/Service/RemapInstanceLock.swift \
                           Tests/HyperKeyFixtures.swift
run HotKeyDispatchTests    Notchcast/Features/HotKeys/Model/DoubleTapModifier.swift \
                           Notchcast/Features/HotKeys/Model/ModifierKey.swift \
                           Notchcast/Features/HotKeys/Model/HotKeyBinding.swift \
                           Notchcast/Features/HotKeys/Model/HyperKey.swift \
                           Notchcast/Features/HotKeys/Model/HIDKeyMapping.swift \
                           Notchcast/Features/HotKeys/Model/HotKeyAction.swift \
                           Notchcast/Features/HotKeys/Service/KeyShortcut.swift \
                           Notchcast/Features/HotKeys/Service/HotKeyManager.swift \
                           Notchcast/Platform/ASCIIKeyboardLayout.swift \
                           Tests/HotKeyDispatchFixtures.swift
run SettingsFileTests      Notchcast/Features/Settings/Model/*.swift \
                           Notchcast/Features/Settings/Service/SettingsFileMonitor.swift \
                           Notchcast/Features/Settings/Service/SettingsFileRepository.swift \
                           Notchcast/Platform/AppPaths.swift
run BackupArchiveTests     Notchcast/Platform/AppPaths.swift \
                           Notchcast/Features/Backup/Model/BackupArchive.swift \
                           Notchcast/Features/Backup/Model/BackupBundle.swift \
                           Notchcast/Features/Backup/Model/BackupCategory.swift \
                           Notchcast/DesignSystem/IconTint.swift \
                           Notchcast/Features/Backup/Model/BackupClipboardItem.swift \
                           Notchcast/Features/Backup/Model/BackupManifest.swift \
                           Notchcast/Features/Backup/Service/BackupStaging.swift \
                           Notchcast/Features/Backup/Model/SettingsBackup.swift \
                           Notchcast/Features/CustomCommands/Model/CustomCommand.swift \
                           Notchcast/Features/Quicklinks/Model/Quicklink.swift \
                           Notchcast/Features/Quicklinks/Model/QuicklinkDestination.swift \
                           Notchcast/Features/WindowManagement/Model/WindowCommand.swift \
                           Notchcast/Features/WindowManagement/Model/WindowCycle.swift \
                           Notchcast/Features/WindowManagement/Model/WindowPlacementEngine.swift \
                           Notchcast/Features/WindowManagement/Model/WindowLayoutAnchor.swift \
                           Notchcast/Features/WindowManagement/Model/WindowLayoutDisplay.swift \
                           Notchcast/Features/WindowManagement/Model/WindowLayout.swift \
                           Notchcast/Features/WindowManagement/Model/WindowLayoutGeometry.swift \
                           Notchcast/Features/WindowManagement/Model/RoomLayoutKind.swift \
                           Notchcast/Features/WindowManagement/Model/RoomLayoutEngine.swift \
                           Notchcast/Features/WindowManagement/Model/RoomGrid.swift \
                           Notchcast/Features/WindowManagement/Model/RoomWindow.swift \
                           Notchcast/Features/WindowManagement/Model/Room.swift \
                           Notchcast/Features/WindowManagement/Model/CustomWindowSize.swift \
                           Notchcast/Features/HotKeys/Model/HotKeyBinding.swift \
                           Notchcast/Features/HotKeys/Model/ModifierKey.swift \
                           Notchcast/Features/HotKeys/Model/HyperKey.swift \
                           Notchcast/Features/HotKeys/Model/HIDKeyMapping.swift \
                           Notchcast/Features/HotKeys/Model/DoubleTapModifier.swift \
                           Notchcast/Features/HotKeys/Service/KeyShortcut.swift \
                           Notchcast/Platform/ASCIIKeyboardLayout.swift \
                           Notchcast/Platform/LocalizedResource.swift
E=Notchcast/Features/Extensions
run SymbolsTests           $E/Service/SymbolCatalog.swift
run ExtensionCleanupTests  $E/Service/ExtensionCleanup.swift \
                           $E/Service/ExtensionCatalog.swift \
                           Notchcast/Platform/AppDisplayName.swift \
                           $E/Model/ExtensionManifest.swift \
                           $E/Model/ExtensionLaunchType.swift \
                           $E/Model/ExtensionRefreshPolicy.swift \
                           $E/Model/ExtensionRefreshState.swift
run ExtensionRefreshTests  $E/Model/ExtensionManifest.swift \
                           Notchcast/Platform/AppDisplayName.swift \
                           $E/Model/ExtensionLaunchType.swift \
                           $E/Model/ExtensionRefreshPolicy.swift \
                           $E/Model/ExtensionRefreshState.swift
run ExtensionMetadataTests $E/Model/ExtensionCommandMetadata.swift \
                           $E/Model/ExtensionMenuBarSnapshot.swift \
                           $E/Service/ExtensionCommandMetadataStore.swift
run ExtensionVersionTests  $E/Model/ExtensionListing.swift \
                           $E/Service/ExtensionVersionStore.swift
run ExtensionStoreTests    $E/Model/ExtensionGitHubSource.swift \
                           $E/Model/ExtensionListing.swift \
                           $E/Model/ExtensionPackageManager.swift \
                           $E/Model/ExtensionStoreResponse.swift
run ExtensionFormTests     $E/Model/ExtensionFormMetrics.swift \
                           $E/Model/ExtensionFormField.swift \
                           $E/UI/ExtensionFormKey.swift \
                           $E/Model/ExtensionDateExpression.swift \
                           $E/UI/ExtensionListKey.swift \
                           Tests/ExtensionListKeyTests.swift
run ExtensionImageSizeTests $E/Model/ExtensionImageSize.swift
run ExtensionSignInTests   $E/Service/ExtensionSignInSession.swift
run ExtensionAccessoryTests $E/Model/RenderNode.swift \
                           $E/Model/ExtensionPickerItem.swift \
                           $E/Model/ExtensionSearchAccessory.swift \
                           $E/Service/ExtensionStorage.swift
run slow ExtensionTests    -parse-as-library \
                           Tests/ExtensionTests+MenuBar.swift \
                           Tests/ExtensionFetchTests.swift \
                           $E/Model/ExtensionLaunchError.swift \
                           $E/Model/ExtensionMenuBarSnapshot.swift \
                           $E/Service/ExtensionStorage.swift \
                           $E/Service/ExtensionMenuBarManager.swift \
                           $E/Model/ExtensionCommandMetadata.swift \
                           $E/Service/ExtensionCommandMetadataStore.swift \
                           $E/UI/ExtensionMenuBarController.swift \
                           $E/UI/ExtensionMenuBarImage.swift \
                           Notchcast/Platform/Appearance.swift \
                           Notchcast/Platform/AppDisplayName.swift \
                           Notchcast/Platform/Images/IconCache.swift \
                           Notchcast/Platform/Images/SystemIconTheme.swift \
                           Notchcast/DesignSystem/Theme.swift \
                           Notchcast/DesignSystem/InterfaceMetrics.swift \
                           $E/Model/ExtensionBootConfig.swift \
                           $E/Model/ExtensionDeepLink.swift \
                           $E/Model/ExtensionLaunchType.swift \
                           $E/Model/ExtensionFormField.swift \
                           $E/Model/ExtensionGridLayout.swift \
                           $E/Model/ExtensionSearchState.swift \
                           $E/Model/ExtensionManifest.swift \
                           $E/Model/ExtensionRefreshPolicy.swift \
                           $E/Model/ExtensionRefreshState.swift \
                           $E/Model/RenderNode.swift \
                           $E/Model/ExtensionPickerItem.swift \
                           $E/Model/ExtensionSearchAccessory.swift \
                           $E/Service/ExtensionCatalog.swift \
                           $E/Service/ExtensionFetcher.swift \
                           Notchcast/Platform/ProcessExit.swift \
                           $E/Service/ExtensionIconCache.swift \
                           $E/Service/ExtensionNodeShims.swift \
                           $E/Service/ExtensionRuntime.swift \
                           $E/Service/ExtensionNameResolver.swift \
                           $E/Service/ExtensionWebSocketBridge.swift \
                           $E/UI/ExtensionAnimatedImage.swift \
                           $E/UI/ExtensionImage.swift \
                           $E/UI/ExtensionScreen.swift \
                           $L/SearchRelevance.swift \
                           Notchcast/Platform/Compression/Zlib.swift \
                           Notchcast/Features/Clipboard/Model/ColorValue.swift \
                           Notchcast/Features/Clipboard/Model/ColorSpaces.swift \
                           Notchcast/DesignSystem/IconTint.swift
run SettingsHistoryTests   Notchcast/Features/Settings/SettingsTab.swift \
                           Notchcast/Features/Settings/SettingsHistory.swift \
                           Notchcast/Features/Settings/SettingsAnchor.swift \
                           Notchcast/Features/Settings/SettingsNavigationState.swift \
                           Notchcast/Features/Settings/SettingsSearchCatalog.swift \
                           $L/SearchRelevance.swift \
                           Notchcast/Platform/LocalizedResource.swift \
                           Notchcast/DesignSystem/IconTint.swift
run UpdatesTests           Notchcast/Features/Updates/Model/*.swift \
                           Notchcast/Features/Updates/Service/BundleSignature.swift \
                           Notchcast/Features/Updates/Service/UpdateSignature.swift
run UpdateCheckTests       Notchcast/Features/Updates/Model/*.swift \
                           Notchcast/Features/Updates/Service/UpdateCheckStore.swift \
                           Notchcast/Platform/AppPaths.swift
run SupportTests           Notchcast/Features/Support/Model/*.swift
run AIProviderTests        Notchcast/Features/Settings/AppSettingsKey.swift \
                           Notchcast/Features/AI/Model/*.swift \
                           Notchcast/Features/AI/Settings/AISettingsStore.swift \
                           Notchcast/Features/AI/Service/CodexAppServerClient.swift \
                           Notchcast/Features/AI/Service/InstalledAIProbe.swift \
                           Notchcast/Platform/ExecutableLocator.swift Notchcast/Platform/ProcessExit.swift
run PlanUsageTests         Notchcast/Features/Settings/AppSettingsKey.swift \
                           Notchcast/Features/AI/Model/*.swift \
                           Notchcast/Features/AI/Service/PlanUsageMonitor.swift \
                           Notchcast/Platform/NotificationToken.swift
run OpenCodeMCPTests       Notchcast/Features/AI/Model/*.swift \
                           Notchcast/Platform/LoopbackListener.swift \
                           Notchcast/Platform/ExecutableLocator.swift Notchcast/Platform/ProcessExit.swift \
                           Notchcast/Features/AI/Service/AIProvider.swift \
                           Notchcast/Features/AI/Service/AIToolLoopProvider.swift \
                           Notchcast/Features/AI/Service/InstalledCLIProvider.swift \
                           Notchcast/Features/AI/Service/OpenCodeMCPBridge.swift
run AIChatTests            Notchcast/Features/AI/Model/AIRequest.swift \
                           Notchcast/Features/AI/Model/AIConnection.swift \
                           Notchcast/Features/AI/Model/AIConversationOpenPolicy.swift \
                           Notchcast/Features/AI/Model/AppleIntelligence.swift \
                           Notchcast/Features/AI/Model/AIAttachmentPolicy.swift \
                           Notchcast/Features/AI/Model/AIRetention.swift \
                           Notchcast/Features/AI/Model/AITool.swift \
                           Notchcast/Features/AI/Model/JSONValue.swift \
                           Notchcast/Features/AI/Model/ChatMessage.swift \
                           Notchcast/Features/AI/Model/ChatSession.swift \
                           Notchcast/Features/AI/Model/ChatPreset.swift \
                           Notchcast/Features/AI/Model/ChatChoices.swift \
                           Notchcast/Features/AI/Model/ChatReferences.swift \
                           Notchcast/Features/AI/Model/ChatTitle.swift \
                           Notchcast/Features/AI/Model/ChatFind.swift \
                           Notchcast/Features/AI/Model/ChatCitations.swift \
                           Notchcast/Features/AI/Model/ChatToolScope.swift \
                           Notchcast/Features/AI/Model/MarkdownBlock.swift \
                           Notchcast/Features/AI/Model/MarkdownMath.swift \
                           Notchcast/Features/AI/Model/MathFormula.swift \
                           Notchcast/Features/AI/Model/MathNode.swift \
                           Notchcast/Features/AI/Model/MathSymbolCatalog.swift \
                           Notchcast/Features/AI/Service/AIProvider.swift \
                           Notchcast/Features/AI/Service/ChatHistoryStore.swift \
                           Notchcast/Features/AI/Model/ChatSyncPayload.swift \
                           Notchcast/Features/AI/Service/AIToolLoopProvider.swift \
                           Notchcast/Features/AI/UI/AIChatState.swift \
                           Notchcast/Features/AI/UI/AIChatSurfacesState.swift \
                           Notchcast/Features/AI/UI/ChatFindState.swift
run AIResponsesTests       Notchcast/Features/AI/Model/AIConnection.swift \
                           Notchcast/Features/AI/Model/AppleIntelligence.swift \
                           Notchcast/Features/AI/Model/AIModelDiscovery.swift \
                           Notchcast/Features/AI/Model/AIRequest.swift \
                           Notchcast/Features/AI/Model/AIRequestBody.swift \
                           Notchcast/Features/AI/Model/AIStreamDecoder.swift \
                           Notchcast/Features/AI/Model/AIResponsesDecoder.swift \
                           Notchcast/Features/AI/Model/ChatReferences.swift \
                           Notchcast/Features/AI/Model/AIThinkTagDecoder.swift \
                           Notchcast/Features/AI/Model/AIProviderFailure.swift \
                           Notchcast/Features/AI/Model/AITool.swift \
                           Notchcast/Features/AI/Model/JSONValue.swift \
                           Notchcast/Features/AI/Service/AIProvider.swift \
                           Notchcast/Features/AI/Service/AIToolLoopProvider.swift
run ChatMarkdownTests      Notchcast/Platform/Appearance.swift \
                           Notchcast/DesignSystem/Theme.swift \
                           Notchcast/Platform/Images/SystemIconTheme.swift \
                           Notchcast/DesignSystem/InterfaceMetrics.swift \
                           Notchcast/Features/Settings/InterfaceSize.swift \
                           Notchcast/Features/AI/Model/AIRequest.swift \
                           Notchcast/Features/AI/Model/AITool.swift \
                           Notchcast/Features/AI/Model/JSONValue.swift \
                           Notchcast/Features/AI/Model/ChatMessage.swift \
                           Notchcast/Features/AI/Model/ChatChoices.swift \
                           Notchcast/Features/AI/Model/ChatReferences.swift \
                           Notchcast/Features/AI/Model/ChatCitations.swift \
                           Notchcast/Features/AI/Model/ChatFind.swift \
                           Notchcast/Features/AI/Model/MarkdownBlock.swift \
                           Notchcast/Features/AI/Model/MarkdownMath.swift \
                           Notchcast/Features/AI/Model/MathFormula.swift \
                           Notchcast/Features/AI/Model/MathNode.swift \
                           Notchcast/Features/AI/Model/MathSymbolCatalog.swift \
                           Notchcast/Features/AI/Model/SyntaxGrammar.swift \
                           Notchcast/Features/AI/Model/SyntaxHighlighter.swift \
                           Notchcast/Features/AI/Model/SyntaxStructuredLexers.swift \
                           Notchcast/Features/AI/UI/ChatTextHighlight.swift \
                           Notchcast/Features/AI/UI/ChatMarkdownRenderer.swift \
                           Notchcast/Features/AI/UI/MathAttachmentCell.swift \
                           Notchcast/Features/AI/UI/MathBox.swift \
                           Notchcast/Features/AI/UI/MathFont.swift \
                           Notchcast/Features/AI/UI/MathLayoutEngine.swift \
                           Notchcast/DesignSystem/IconTint.swift
run SyntaxHighlightTests   Notchcast/Features/AI/Model/SyntaxGrammar.swift \
                           Notchcast/Features/AI/Model/SyntaxHighlighter.swift \
                           Notchcast/Features/AI/Model/SyntaxStructuredLexers.swift
run MCPTests               Notchcast/Features/Settings/AppSettingsKey.swift \
                           Notchcast/Features/AI/Model/AIConnection.swift \
                           Notchcast/Features/AI/Model/AppleIntelligence.swift \
                           Notchcast/Features/AI/Model/AITool.swift \
                           Notchcast/Features/AI/Model/AIToolServer.swift \
                           Notchcast/Features/AI/Model/JSONValue.swift \
                           Notchcast/Features/MCP/Model/*.swift \
                           Notchcast/Features/MCP/Settings/MCPSettingsStore.swift
run -O TextDiffTests       Notchcast/Features/QuickActions/Model/TextDiffEngine.swift
run index TextDiffPerformanceTests Notchcast/Features/QuickActions/Model/TextDiffEngine.swift
run QuickActionTests       Notchcast/Features/Settings/AppSettingsKey.swift \
                           Notchcast/Features/AI/Model/AIConnection.swift \
                           Notchcast/Features/AI/Model/AppleIntelligence.swift \
                           Notchcast/Features/AI/Model/ChatGPTSubscription.swift \
                           Notchcast/Features/AI/Model/InstalledAI.swift \
                           Notchcast/Features/QuickActions/Model/BuiltInQuickAction.swift \
                           Notchcast/Features/QuickActions/Model/CustomQuickAction.swift \
                           Notchcast/Features/QuickActions/Model/CustomQuickActionStore.swift \
                           Notchcast/Features/QuickActions/Model/QuickAction.swift \
                           Notchcast/Features/QuickActions/Model/QuickActionFailure.swift \
                           Notchcast/Features/QuickActions/Model/QuickActionPrompt.swift \
                           Notchcast/Features/QuickActions/Model/QuickActionSettings.swift \
                           Notchcast/Features/QuickActions/Settings/QuickActionSettingsStore.swift \
                           Notchcast/Platform/LocalizedResource.swift
run AppleIntelligenceTests Notchcast/Features/Settings/AppSettingsKey.swift \
                           Notchcast/Features/AI/Model/*.swift \
                           Notchcast/Features/AI/Service/AIProvider.swift \
                           Notchcast/Features/AI/Service/AppleIntelligenceProvider.swift
run MCPOAuthTests          Notchcast/Platform/ExecutableLocator.swift \
                           Notchcast/Platform/LoopbackListener.swift \
                           Notchcast/Platform/ProcessExit.swift \
                           Notchcast/Platform/KeychainSecretStore.swift \
                           Notchcast/Features/Settings/AppSettingsKey.swift \
                           Notchcast/Features/AI/Model/AIConnection.swift \
                           Notchcast/Features/AI/Model/AppleIntelligence.swift \
                           Notchcast/Features/AI/Model/AITool.swift \
                           Notchcast/Features/AI/Model/AIToolServer.swift \
                           Notchcast/Features/AI/Model/AIStreamDecoder.swift \
                           Notchcast/Features/AI/Model/AIResponsesDecoder.swift \
                           Notchcast/Features/AI/Model/ChatReferences.swift \
                           Notchcast/Features/AI/Model/AIProviderFailure.swift \
                           Notchcast/Features/AI/Model/AIThinkTagDecoder.swift \
                           Notchcast/Features/AI/Model/AIRequest.swift \
                           Notchcast/Features/AI/Model/JSONValue.swift \
                           Notchcast/Features/MCP/Model/*.swift \
                           Notchcast/Features/MCP/Service/*.swift $SYNC
run slow MCPStdioTests     Notchcast/Platform/ExecutableLocator.swift \
                           Notchcast/Platform/LoopbackListener.swift \
                           Notchcast/Platform/ProcessExit.swift \
                           Notchcast/Platform/KeychainSecretStore.swift \
                           Notchcast/Features/Settings/AppSettingsKey.swift \
                           Notchcast/Features/AI/Model/AIConnection.swift \
                           Notchcast/Features/AI/Model/AppleIntelligence.swift \
                           Notchcast/Features/AI/Model/AITool.swift \
                           Notchcast/Features/AI/Model/AIToolServer.swift \
                           Notchcast/Features/AI/Model/AIStreamDecoder.swift \
                           Notchcast/Features/AI/Model/AIResponsesDecoder.swift \
                           Notchcast/Features/AI/Model/ChatReferences.swift \
                           Notchcast/Features/AI/Model/AIProviderFailure.swift \
                           Notchcast/Features/AI/Model/AIThinkTagDecoder.swift \
                           Notchcast/Features/AI/Model/AIRequest.swift \
                           Notchcast/Features/AI/Model/JSONValue.swift \
                           Notchcast/Features/MCP/Model/*.swift \
                           Notchcast/Features/MCP/Service/*.swift $SYNC

if [ "$emit_db" -eq 1 ]; then
    printf ']\n' >> "$DB"
    [ -f .compile ] || echo '[]' > .compile
    node -e '
const fs = require("node:fs");
const [comp, db] = process.argv.slice(1);
const existing = JSON.parse(fs.readFileSync(comp, "utf8"));
const harnesses = JSON.parse(fs.readFileSync(db, "utf8"));
const kept = existing.filter((e) => !(e.files || []).some((f) => f.includes("/Tests/")));
fs.writeFileSync(comp, JSON.stringify([...kept, ...harnesses], null, 1));
console.log(harnesses.length + " harness entries indexed into .compile");
' .compile "$DB"
    exit 0
fi

if [ "$ran" -eq 0 ]; then
    echo "No harness named '$only'." >&2
    exit 2
fi

# `sort -s` is stable, so the slow harnesses lead and everything else keeps its declaration order.
JOBS="${NOTCHCAST_TEST_JOBS:-4}"
export NOTCHCAST_TEST_TIMEOUT="${NOTCHCAST_TEST_TIMEOUT:-300}"
started=$SECONDS

# Numbers each result, and names what is still running whenever the output goes quiet.
report() {
    local finished=0 line asked running file
    while :; do
        asked=$SECONDS
        if IFS= read -r -t 15 line; then
            case "$line" in
                "dispatch "*)
                    [ "$finished" -eq "$ran" ] || return 1
                    return "${line#dispatch }";;
            esac
            finished=$((finished + 1))
            printf '[%*d/%d] %s\n' "${#ran}" "$finished" "$ran" "$line"
            continue
        fi
        # Bash 3.2 returns the same status for a timeout and EOF; only EOF comes back at once.
        if [ $((SECONDS - asked)) -lt 10 ]; then return 1; fi
        running=""
        for file in "$BIN"/*.running; do
            [ -e "$file" ] && running="$running $(basename "$file" .running)"
        done
        printf '        \033[2mstill running after %ds:%s\033[0m\n' $((SECONDS - started)) "$running"
    done
}

dispatch() {
    [ -s "$1" ] || return 0
    sort -s -k1,1n "$1" | cut -d' ' -f2- | xargs -P "$2" -L1 "$SELF" --exec
}

# Without this the suite reports "all passed" whenever dispatch itself dies and no harness ran.
if ! {
    dispatch "$QUEUE" "$JOBS"
    echo "dispatch $?"
} | report; then
    echo "harness dispatch failed; no result below can be trusted" >&2
    exit 1
fi
elapsed=$((SECONDS - started))

# A compiler diagnostic is far longer than PIPE_BUF, so the workers log it and it is replayed here.
while read -r _ name _; do
    if [ -f "$BIN/$name.failed" ]; then failed+=("$name"); fi
done < "$QUEUE"

if [ ${#failed[@]} -gt 0 ]; then
    for name in "${failed[@]}"; do
        printf '\n\033[31m--- %s ---\033[0m\n' "$name"
        cat "$BIN/$name.log"
    done
    printf '\n\033[31mFAILED\033[0m  %d of %d harness(es) failed in %ds: %s\n' \
        "${#failed[@]}" "$ran" "$elapsed" "${failed[*]}" >&2
    exit 1
fi
printf '\n\033[32mPASSED\033[0m  All %d harness(es) passed in %ds.\n' "$ran" "$elapsed"
