import { View, div } from "gpui-kit";
import { v_flex, h_flex, InputState, Input } from "gpui-base";
import { run, props, closeOverlay, spaces, panes, theme, home } from "herdr";

const HOME = home();

const PROJECTS = [
  { label: "neoscan", folder: `${HOME}/workspace/indent/neoscan`, display: "~/workspace/indent/neoscan" },
  { label: "indentm", folder: `${HOME}/workspace/indent/indentm`, display: "~/workspace/indent/indentm" },
  { label: "backend", folder: `${HOME}/workspace/indent/backend`, display: "~/workspace/indent/backend" },
];

const COMMANDS = [
  { id: "__shell__", title: "Shell", subtitle: "Open empty interactive shell", argv: null },
  { id: "g", title: "g", subtitle: "agy --dangerously-skip-permissions", argv: ["agy", "--dangerously-skip-permissions"] },
  { id: "p", title: "p", subtitle: "pi", argv: ["pi"] },
];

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

function openProjectTab(project, argv) {
  const existing = findProjectSpace(project.folder, project.label);
  if (existing) {
    run("space.select", { id: existing.id });
    run("tab.new", argv ? { space: existing.id, folder: project.folder, argv } : { space: existing.id, folder: project.folder });
  } else {
    run("space.new", argv ? { folder: project.folder, machine: "", argv } : { folder: project.folder, machine: "" });
  }
}

export default class ProjectPicker extends View {
  step = "project";
  project = null;
  filter = "";
  index = 0;

  init(_props, cx) {
    this.createInput("Filter projects…", cx);
  }

  createInput(placeholder, cx) {
    this.filter = "";
    this.index = 0;
    this.input = InputState.new({ placeholder });
    this.input.on("change", (_e, cx) => {
      this.filter = this.input.value();
      this.index = 0;
      cx.notify();
    });
    this.input.on("submit", (_e, cx) => {
      const rows = this.rows();
      const chosen = rows[this.index] ?? rows[0];
      if (chosen) this.select(chosen, cx);
    });
    this.input.focus();
    cx.timer.after(120, () => this.input.focus());
  }

  rows() {
    const q = this.filter.trim().toLowerCase();
    if (this.step === "project") {
      return PROJECTS.filter((p) => !q || p.label.toLowerCase().includes(q) || p.display.toLowerCase().includes(q)).map((p) => ({
        id: p.label,
        title: p.label,
        subtitle: p.display,
        project: p,
      }));
    }
    const base = COMMANDS.filter((c) => !q || c.title.toLowerCase().includes(q) || c.subtitle.toLowerCase().includes(q));
    const raw = this.filter.trim();
    if (raw && !COMMANDS.some((c) => c.id === raw)) {
      base.push({
        id: "__custom__",
        title: raw,
        subtitle: `Run "${raw}" in interactive zsh`,
        argv: ["zsh", "-ic", raw],
      });
    }
    return base;
  }

  select(item, cx) {
    if (this.step === "project") {
      this.project = item.project;
      this.step = "command";
      this.createInput("Pick or type a command…", cx);
      cx.notify();
      return;
    }
    const p = props();
    if (p?.overlay) closeOverlay(p.overlay);
    openProjectTab(this.project, item.argv);
  }

  render() {
    const t = theme();
    const rows = this.rows();
    if (this.index >= rows.length) this.index = Math.max(0, rows.length - 1);

    const heading = this.step === "project" ? "Open project" : `${this.project.label}: Command`;

    return v_flex()
      .id("project-picker")
      .on_key_down((e, cx) => {
        if (e.key === "down") {
          if (rows.length > 0) this.index = (this.index + 1) % rows.length;
          cx.notify();
        } else if (e.key === "up") {
          if (rows.length > 0) this.index = (this.index - 1 + rows.length) % rows.length;
          cx.notify();
        } else if (e.key === "escape") {
          if (this.step === "command") {
            this.step = "project";
            this.project = null;
            this.createInput("Filter projects…", cx);
            cx.notify();
          } else {
            const p = props();
            if (p?.overlay) closeOverlay(p.overlay);
          }
        } else {
          return;
        }
        cx.stop_propagation();
      })
      .size_full()
      .p(14)
      .gap(10)
      .rounded(10)
      .bg(t.popover)
      .text_size(13)
      .child(
        h_flex()
          .items_center()
          .child(div().flex_1().text_size(13).font_semibold().text_color(t.foreground).child(heading))
          .child(div().text_size(11).text_color(t.dim).child(this.step === "command" ? "Esc back" : "Esc")),
      )
      .child(
        Input.new(this.input)
          .h(34)
          .px(10)
          .rounded(8)
          .border_1()
          .border_color(t.accent)
          .bg(t.background)
          .text_size(13)
          .text_color(t.foreground),
      )
      .child(
        v_flex()
          .flex_1()
          .min_h(0)
          .gap(4)
          .overflow_y_scrollbar()
          .children(
            rows.map((row, idx) => {
              const active = idx === this.index;
              return h_flex()
                .id(`row-${row.id}-${idx}`)
                .h(36)
                .px(10)
                .gap(8)
                .items_center()
                .rounded(7)
                .cursor_pointer()
                .bg(active ? t.raised : t.popover)
                .hover((s) => s.bg(t.raised))
                .on_click((_e, cx) => this.select(row, cx))
                .child(div().font_semibold().text_color(active ? t.accent : t.foreground).child(row.title))
                .child(div().flex_1().text_size(11).text_color(t.muted).child(row.subtitle));
            }),
          ),
      );
  }
}
