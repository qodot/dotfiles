import { View, div } from "gpui-kit";
import { v_flex, h_flex } from "gpui-base";
import { run, props, closeOverlay, spaces, panes, theme, home } from "herdr";

const PROJECT = {
  key: "b",
  label: "backend",
  folder: `${home()}/workspace/indent/backend`,
};
const CMD_G = ["agy", "--dangerously-skip-permissions"];
const CMD_P = ["pi"];

function matchesFolder(path, folder) {
  if (!path) return false;
  const clean = path.replace(/\/+$/, "");
  return clean === folder || clean.startsWith(`${folder}/`);
}

function findProjectSpace(folder, label) {
  const allPanes = panes();
  const paneByTab = new Map();
  for (const p of allPanes) {
    const list = paneByTab.get(p.tab) ?? [];
    list.push(p);
    paneByTab.set(p.tab, list);
  }
  let labelMatch = null;
  for (const s of spaces()) {
    if (s.machine !== null) continue;
    if (!labelMatch && s.name === label) labelMatch = s;
    if (matchesFolder(s.folder, folder)) return s;
    for (const tab of s.tabs) {
      const tabPanes = paneByTab.get(tab.id) ?? [];
      if (tabPanes.some((p) => matchesFolder(p.cwd, folder))) return s;
    }
  }
  return labelMatch;
}

export default class OpenBackend extends View {
  init(_props, cx) {
    this.handle = cx.focus_handle();
    this.handle.focus();
  }

  launch(argv) {
    const p = props();
    if (p?.overlay) closeOverlay(p.overlay);
    const existing = findProjectSpace(PROJECT.folder, PROJECT.label);
    if (existing) {
      run("space.select", { id: existing.id });
      run("tab.new", argv ? { space: existing.id, folder: PROJECT.folder, argv } : { space: existing.id, folder: PROJECT.folder });
    } else {
      run("space.new", argv ? { folder: PROJECT.folder, machine: "", argv } : { folder: PROJECT.folder, machine: "" });
    }
  }

  render() {
    const t = theme();
    const keyBtn = (id, key, label, argv) =>
      h_flex()
        .id(id)
        .flex_1()
        .h(36)
        .px(12)
        .gap(8)
        .items_center()
        .justify_center()
        .rounded(8)
        .border_1()
        .border_color(t.border)
        .bg(t.raised)
        .text_color(t.foreground)
        .cursor_pointer()
        .hover((s) => s.opacity(0.85))
        .on_click(() => this.launch(argv))
        .child(div().px(6).py(2).rounded(4).bg(t.surface).text_size(11).font_semibold().text_color(t.accent).child(key))
        .child(div().text_size(12).child(label));

    return v_flex()
      .id("open-backend")
      .track_focus(this.handle)
      .on_key_down((e, cx) => {
        if (e.key === "g") this.launch(CMD_G);
        else if (e.key === "p") this.launch(CMD_P);
        else if (e.key === "enter" || e.key === PROJECT.key) this.launch(null);
        else if (e.key === "escape") {
          const p = props();
          if (p?.overlay) closeOverlay(p.overlay);
        } else {
          return;
        }
        cx.stop_propagation();
      })
      .size_full()
      .p(16)
      .gap(12)
      .rounded(10)
      .bg(t.popover)
      .text_size(13)
      .child(
        h_flex()
          .items_center()
          .child(div().flex_1().text_size(14).font_semibold().text_color(t.foreground).child(PROJECT.label))
          .child(div().text_size(11).text_color(t.dim).child("Esc")),
      )
      .child(
        h_flex()
          .gap(8)
          .child(keyBtn("run-g", "G", "agy", CMD_G))
          .child(keyBtn("run-p", "P", "pi", CMD_P))
          .child(keyBtn("run-shell", "B/↵", "Shell", null)),
      );
  }
}
