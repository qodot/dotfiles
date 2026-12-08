import { View, div } from "gpui-kit";
import { v_flex, h_flex } from "gpui-base";
import { run, props, closeOverlay, spaces, theme } from "herdr";

function activeTab() {
  const space = spaces().find((s) => s.active);
  return space?.tabs.find((t) => t.active) ?? null;
}

export default class ConfirmCloseTab extends View {
  init(_props, cx) {
    this.handle = cx.focus_handle();
    this.handle.focus();
  }

  confirm() {
    const p = props();
    const tab = activeTab();
    if (p?.overlay) closeOverlay(p.overlay);
    if (tab) {
      run("tab.close", { id: tab.id, confirmed: true });
    } else {
      run("tab.close", { confirmed: true });
    }
  }

  cancel() {
    const p = props();
    if (p?.overlay) closeOverlay(p.overlay);
  }

  render() {
    const t = theme();
    const tab = activeTab();
    const title = tab?.name ? `Close "${tab.name}"?` : "Close current tab?";

    const btn = (id, label, primary, onClick) =>
      h_flex()
        .id(id)
        .h(32)
        .px(14)
        .items_center()
        .rounded(8)
        .border_1()
        .border_color(primary ? t.solid : t.input)
        .bg(primary ? t.solid : t.raised)
        .text_color(primary ? t.solid_foreground : t.foreground)
        .cursor_pointer()
        .hover((s) => s.opacity(0.88))
        .on_click(onClick)
        .child(label);

    return v_flex()
      .id("confirm-close-tab")
      .track_focus(this.handle)
      .on_key_down((e, cx) => {
        if (e.key === "enter") this.confirm();
        else if (e.key === "escape") this.cancel();
        else return;
        cx.stop_propagation();
      })
      .size_full()
      .p(18)
      .gap(12)
      .rounded(10)
      .bg(t.popover)
      .text_size(13)
      .child(
        h_flex()
          .items_center()
          .child(div().flex_1().text_size(14).font_semibold().text_color(t.foreground).child(title))
          .child(div().text_size(11).text_color(t.dim).child("Esc")),
      )
      .child(div().flex_1().text_size(12).text_color(t.muted).child("Press Enter to close, Esc to cancel."))
      .child(
        h_flex()
          .justify_end()
          .gap(8)
          .text_size(12)
          .child(btn("cancel", "Cancel", false, () => this.cancel()))
          .child(btn("close", "Close", true, () => this.confirm())),
      );
  }
}
