import { View, div } from "gpui-kit";
import { v_flex, h_flex } from "gpui-base";
import { exec, home, theme } from "herdr";
import { readFile } from "fs/promises";

const POLL_MS = 60_000;
const ZAI_QUOTA_URL = "https://api.z.ai/api/monitor/usage/quota/limit";
const HOME = home();

function roundPct(frac) {
  if (typeof frac !== "number" || Number.isNaN(frac)) return null;
  return Math.max(0, Math.min(100, Math.round(frac * 100)));
}

async function resolveAgyBin() {
  const candidates = [
    `${HOME}/.local/bin/agy`,
    "/opt/homebrew/bin/agy",
    "/usr/local/bin/agy",
  ];
  for (const bin of candidates) {
    const { code } = await exec("test", ["-x", bin]);
    if (code === 0) return bin;
  }
  return "agy";
}

async function resolveZaiApiKey() {
  try {
    const raw = await readFile(`${HOME}/.config/glm-acp-agent/credentials.json`, "utf8");
    const data = JSON.parse(raw);
    if (typeof data?.z_ai_api_key === "string" && data.z_ai_api_key) {
      return data.z_ai_api_key;
    }
  } catch {}

  try {
    const raw = await readFile(`${HOME}/.zcode/v2/credentials.json`, "utf8");
    const data = JSON.parse(raw);
    if (data && typeof data === "object") {
      for (const [k, v] of Object.entries(data)) {
        if (/^account-provider:coding-plan:.*:api-key$/.test(k)) {
          if (typeof v === "string" && v) return v;
          if (typeof v?.apiKey === "string" && v.apiKey) return v.apiKey;
        }
      }
    }
  } catch {}

  return null;
}

async function fetchAgyUsage() {
  const bin = await resolveAgyBin();
  const { code, stdout } = await exec(bin, ["usage", "--json"]);
  if (code !== 0 || !stdout) return null;

  const data = JSON.parse(stdout);
  const groups = data?.command?.data?.groups;
  if (!Array.isArray(groups)) return null;

  let h5 = null;
  let weekly = null;
  for (const g of groups) {
    if (!Array.isArray(g?.buckets)) continue;
    for (const b of g.buckets) {
      if (b?.id === "gemini-5h") h5 = roundPct(b.remaining_fraction);
      else if (b?.id === "gemini-weekly") weekly = roundPct(b.remaining_fraction);
    }
  }
  if (h5 === null && weekly === null) return null;
  return { h5, weekly };
}

async function fetchZcodeUsage() {
  const apiKey = await resolveZaiApiKey();
  if (!apiKey) return null;

  const { code, stdout } = await exec("/usr/bin/curl", [
    "-sS",
    "--max-time",
    "15",
    "-H",
    `Authorization: Bearer ${apiKey}`,
    ZAI_QUOTA_URL,
  ]);
  if (code !== 0 || !stdout) return null;

  const data = JSON.parse(stdout);
  const limits = data?.data?.limits;
  if (!Array.isArray(limits)) return null;

  let h5 = null;
  let weekly = null;
  for (const lim of limits) {
    let pct = null;
    if (typeof lim?.remaining === "number" && typeof lim?.usage === "number" && lim.usage > 0) {
      pct = roundPct(lim.remaining / lim.usage);
    } else if (typeof lim?.percentage === "number") {
      pct = Math.max(0, Math.min(100, 100 - Math.round(lim.percentage)));
    }
    if (lim?.unit === 3 && lim?.number === 5) h5 = pct;
    else if (lim?.unit === 6 && lim?.number === 1) weekly = pct;
  }
  if (h5 === null && weekly === null) return null;
  return { h5, weekly };
}

function toneColor(t, pct) {
  if (pct === null) return t.dim;
  if (pct >= 50) return t.done;
  if (pct >= 20) return t.working;
  return t.blocked;
}

export default class UsageMonitor extends View {
  agy = null;
  zcode = null;
  loading = true;
  width = 240;

  init(_props, cx) {
    cx.spawn(async (cx) => {
      for (;;) {
        await this.refresh(cx);
        await cx.sleep(POLL_MS);
      }
    });
  }

  async refresh(cx) {
    this.loading = true;
    cx.notify();
    const [agyRes, zcodeRes] = await Promise.all([
      fetchAgyUsage().catch(() => null),
      fetchZcodeUsage().catch(() => null),
    ]);
    if (agyRes) this.agy = agyRes;
    if (zcodeRes) this.zcode = zcodeRes;
    this.loading = false;
    cx.notify();
  }

  render() {
    const t = theme();
    const narrow = this.width < 150;

    if (narrow) {
      return h_flex()
        .id("usage-monitor-rail")
        .size_full()
        .items_center()
        .justify_center()
        .border_t_1()
        .border_color(t.border)
        .cursor_pointer()
        .on_size_change((s, cx) => {
          if (Math.abs(s.width - this.width) > 4) {
            this.width = s.width;
            cx.notify();
          }
        })
        .on_click((_e, cx) => cx.spawn((c) => this.refresh(c)))
        .child(
          div()
            .text_size(10)
            .font_semibold()
            .text_color(toneColor(t, this.agy?.h5 ?? null))
            .child(this.agy?.h5 != null ? `${this.agy.h5}%` : "…"),
        );
    }

    const meter = (label, pct) => {
      const color = toneColor(t, pct);
      const fillWidth = pct === null ? 0 : Math.max(2, Math.round((pct / 100) * 34));
      return h_flex()
        .gap(5)
        .items_center()
        .child(div().text_size(10).text_color(t.dim).child(label))
        .child(
          h_flex()
            .w(34)
            .h(4)
            .rounded(2)
            .bg(t.raised)
            .overflow_hidden()
            .when(fillWidth > 0, (el) => el.child(div().w(fillWidth).h_full().rounded(2).bg(color))),
        )
        .child(
          div()
            .w(28)
            .text_size(10.5)
            .font_semibold()
            .text_color(pct === null ? t.dim : t.foreground)
            .child(pct === null ? "…" : `${pct}%`),
        );
    };

    const row = (name, data) =>
      h_flex()
        .items_center()
        .gap(6)
        .child(div().w(38).text_size(11).font_semibold().text_color(t.muted).child(name))
        .child(meter("5h", data?.h5 ?? null))
        .child(meter("w", data?.weekly ?? null));

    return v_flex()
      .id("usage-monitor")
      .size_full()
      .px(12)
      .py(8)
      .gap(6)
      .justify_center()
      .border_t_1()
      .border_color(t.border)
      .cursor_pointer()
      .hover((s) => s.bg(t.raised))
      .on_size_change((s, cx) => {
        if (Math.abs(s.width - this.width) > 4) {
          this.width = s.width;
          cx.notify();
        }
      })
      .on_click((_e, cx) => {
        if (!this.loading) cx.spawn((c) => this.refresh(c));
      })
      .child(row("agy", this.agy))
      .child(row("zcode", this.zcode));
  }
}
