#!/usr/bin/env bash
set -euo pipefail
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$repo"
features=lean,jemalloc,osc_hyperlinks,render_continuous_block_selections_with_single_border,shell_selector,minimalist_ui,avatar_in_tab_bar,full_screen_zen_mode,ligatures,box_drawing_glyphs,rect_selection,kitty_images,validate_autosuggestions,clear_autosuggestion_on_escape,tab_close_button_on_left,allow_opening_file_links_using_editor_env,undo_closed_panes,ui_zoom,async_find,classic_completions,force_classic_completions,pluggable_notifications,codex_plugin,new_tab_styling,richtext_multiselect,kitty_keyboard_protocol,trim_trailing_blank_lines,skip_firebase_anonymous_user,settings_file,terminal_lifecycle_recovery,ime_marked_text,native_shell_completions,history_search_ranking_v2
command=build
profile=lean
artifact_dir=lean
case "${1:-}" in
    --dev | --check)
        if [[ "$1" == --check ]]; then
            command=check
        fi
        shift
        profile=dev
        artifact_dir=debug
        ;;
esac

export CARGO_BUILD_JOBS="${CARGO_BUILD_JOBS:-4}"
rustc_wrapper="${RUSTC_WRAPPER:-}"
if [[ "$profile" == dev && "${rustc_wrapper##*/}" == sccache ]]; then
    export SCCACHE_ALLOW_INCREMENTAL="${SCCACHE_ALLOW_INCREMENTAL:-1}"
fi
/usr/bin/nice -n 10 cargo "$command" --locked --package warp --bin warp-oss --profile "$profile" \
    --no-default-features --features "$features" "$@"
if [[ "$command" == build ]]; then
    printf '%s/%s/warp-oss\n' "${CARGO_TARGET_DIR:-$repo/target}${CARGO_BUILD_TARGET:+/$CARGO_BUILD_TARGET}" "$artifact_dir"
fi
