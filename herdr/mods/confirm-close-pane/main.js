import { View, div } from "gpui-kit";
import { v_flex, h_flex } from "gpui-base";
import { run, props, closeOverlay, panes, theme } from "herdr";

function focusedPane() {
  return panes().find((p) => p.focused) ?? null;
}

export default class ConfirmClosePane extends View {
  init(_props, cx) {
    this.handle = cx.focus_handle();
    this.handle.focus();
  }

  confirm() {
    const p = props();
    const pane = focusedPane();
    if (p?.overlay) closeOverlay(p.overlay);
    if (pane) {
      run("pane.close", { pane: pane.pane });
    } else {
      run("pane.close", {});
    }
  }

  cancel() {
    const p = props();
    if (p?.overlay) closeOverlay(p.overlay);
  }

  render() {
    const t = theme();
    const pane = focusedPane();
    const label = pane?.name || pane?.title;
    const title = label ? `Close "${label}"?` : "Close current pane?";

    const btn = (id, labelText, primary, onClick) =>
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
        .child(labelText);

    return v_flex()
      .id("confirm-close-pane")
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
