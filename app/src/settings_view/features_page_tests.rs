use warpui::{App, AppContext, SingletonEntity as _, TypedActionView as _, ViewHandle};

use super::*;
use crate::settings_view::SettingsView;
use crate::settings_view::pane_manager::SettingsPaneManager;
use crate::settings_view::settings_page::{MatchData, SettingsPage};
use crate::workspace::view::tests::{initialize_app, mock_workspace};

fn features_page(
    settings_view: &ViewHandle<SettingsView>,
    ctx: &AppContext,
) -> ViewHandle<FeaturesPageView> {
    let Some(SettingsPage {
        view_handle: SettingsPageViewHandle::Features(page),
        ..
    }) = settings_view
        .as_ref(ctx)
        .settings_page(SettingsSection::Features)
    else {
        panic!("the settings view has a Features page");
    };
    page.clone()
}

/// Lean builds no coding agents page, so the Features page carries the toolbar toggle.
#[test]
fn lean_features_page_toggles_the_coding_agent_toolbar() {
    App::test((), |mut app| async move {
        initialize_app(&mut app);
        let workspace = mock_workspace(&mut app);
        let window_id = workspace.update(&mut app, |_, ctx| ctx.window_id());
        let settings_view =
            app.read(|ctx| SettingsPaneManager::as_ref(ctx).settings_view(window_id));
        let page = app.read(|ctx| features_page(&settings_view, ctx));

        page.update(&mut app, |view, ctx| {
            assert!(matches!(
                view.page.update_filter("opencode", ctx),
                MatchData::Countable(1)
            ));
        });
        app.read(|ctx| assert!(AISettings::as_ref(ctx).cli_agent_toolbar_enabled()));

        for enabled in [false, true] {
            page.update(&mut app, |view, ctx| {
                view.handle_action(&FeaturesPageAction::ToggleCodingAgentToolbar, ctx);
            });
            app.read(|ctx| {
                assert_eq!(AISettings::as_ref(ctx).cli_agent_toolbar_enabled(), enabled);
            });
        }
    });
}
