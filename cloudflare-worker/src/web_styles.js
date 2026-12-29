/**
 * CloudeX Web - Frosted Slate & Vibrant Geometric Glass Dashboard
 * Inspired by dark frosted slate glass, lavender-indigo active pills,
 * vibrant geometric pink/sky-blue feature cards, colorful circular badges,
 * smooth white line reports, and multi-segment donut rings.
 */
export const WEB_PORTAL_CSS = `
:root {
  --outer-bg: #1A1B27;
  --bg: #202130;
  --sidebar-bg: rgba(30, 31, 46, 0.82);
  --surface: rgba(255, 255, 255, 0.065);
  --surface-solid: #282A3E;
  --surface-elevated: rgba(255, 255, 255, 0.095);
  --surface-hover: rgba(255, 255, 255, 0.13);

  --glass-card: linear-gradient(155deg, rgba(255, 255, 255, 0.095) 0%, rgba(255, 255, 255, 0.035) 100%);
  --glass-card-hover: linear-gradient(155deg, rgba(255, 255, 255, 0.13) 0%, rgba(255, 255, 255, 0.055) 100%);
  --glass-modal: rgba(31, 33, 49, 0.92);
  --glass-border: rgba(255, 255, 255, 0.12);
  --glass-border-strong: rgba(255, 255, 255, 0.22);
  --glass-sheen: inset 0 1px 0 rgba(255, 255, 255, 0.20), inset 0 0 0 0.5px rgba(255, 255, 255, 0.05);

  --border: rgba(255, 255, 255, 0.10);
  --border-subtle: rgba(255, 255, 255, 0.075);
  --border-strong: rgba(255, 255, 255, 0.20);

  --text: #F7F7FC;
  --text-secondary: #B8BAD0;
  --text-muted: #8487A3;

  /* Vibrant Reference Accents */
  --lavender: #7576D8;
  --lavender-hover: #6566C9;
  --lavender-soft: rgba(117, 118, 216, 0.18);
  --sky: #45B7F8;
  --sky-soft: rgba(69, 183, 248, 0.18);
  --purple: #A855F7;
  --purple-soft: rgba(168, 85, 247, 0.18);
  --orange: #F97316;
  --orange-soft: rgba(249, 115, 22, 0.18);
  --green: #22C55E;
  --green-soft: rgba(34, 197, 94, 0.18);
  --pink: #F9A8D4;
  --error: #F46B7A;
  --error-soft: rgba(244, 107, 122, 0.18);

  --accent: var(--lavender);
  --accent-hover: var(--lavender-hover);
  --accent-soft: var(--lavender-soft);
  --success: var(--green);
  --success-soft: var(--green-soft);
  --warning: var(--orange);
  --warning-soft: var(--orange-soft);
  --info: var(--sky);
  --info-soft: var(--sky-soft);

  --shadow-sm: 0 10px 28px rgba(8, 9, 18, 0.30);
  --shadow-md: 0 18px 44px rgba(8, 9, 18, 0.46);
  --radius-xl: 22px;
  --radius-lg: 18px;
  --radius: 14px;
  --radius-sm: 11px;
  --radius-xs: 8px;
  --ease: cubic-bezier(0.22, 1, 0.36, 1);
}

[data-theme="light"] {
  --outer-bg: #E9ECF5;
  --bg: #F4F5FA;
  --sidebar-bg: rgba(255, 255, 255, 0.80);
  --surface: rgba(255, 255, 255, 0.78);
  --surface-solid: #FFFFFF;
  --surface-elevated: rgba(255, 255, 255, 0.92);
  --surface-hover: rgba(117, 118, 216, 0.08);

  --glass-card: linear-gradient(155deg, rgba(255, 255, 255, 0.88) 0%, rgba(255, 255, 255, 0.66) 100%);
  --glass-card-hover: linear-gradient(155deg, rgba(255, 255, 255, 0.96) 0%, rgba(255, 255, 255, 0.80) 100%);
  --glass-modal: rgba(255, 255, 255, 0.94);
  --glass-border: rgba(30, 32, 54, 0.10);
  --glass-border-strong: rgba(30, 32, 54, 0.18);
  --glass-sheen: inset 0 1px 0 rgba(255, 255, 255, 0.96);

  --border: rgba(30, 32, 54, 0.09);
  --border-subtle: rgba(30, 32, 54, 0.07);
  --border-strong: rgba(30, 32, 54, 0.16);

  --text: #1B1D2E;
  --text-secondary: #535670;
  --text-muted: #7C809B;

  --lavender: #6364C7;
  --lavender-hover: #5253B5;
  --lavender-soft: rgba(99, 100, 199, 0.13);

  --shadow-sm: 0 8px 24px rgba(30, 32, 54, 0.06);
  --shadow-md: 0 16px 38px rgba(30, 32, 54, 0.11);
}

* { box-sizing: border-box; }

html, body {
  margin: 0;
  padding: 0;
  background-color: var(--bg);
  background-image:
    radial-gradient(640px circle at 15% 10%, rgba(117, 118, 216, 0.18), transparent 56%),
    radial-gradient(560px circle at 86% 18%, rgba(69, 183, 248, 0.12), transparent 55%),
    radial-gradient(540px circle at 74% 88%, rgba(249, 168, 212, 0.10), transparent 58%);
  background-attachment: fixed;
  color: var(--text);
  font-family: 'Inter', -apple-system, BlinkMacSystemFont, sans-serif;
  font-feature-settings: "cv02", "cv03", "cv04", "cv11";
  -webkit-font-smoothing: antialiased;
  height: 100%;
  overflow: hidden;
  transition: background-color 200ms ease, color 200ms ease;
}

code, pre, .mono { font-family: 'JetBrains Mono', monospace; }
.num { font-variant-numeric: tabular-nums; }
.ico { width: 17px; height: 17px; flex-shrink: 0; stroke: currentColor; fill: none; stroke-width: 1.8; stroke-linecap: round; stroke-linejoin: round; }

:focus-visible { outline: 2px solid var(--sky); outline-offset: 2px; }

.app-shell {
  display: flex;
  height: 100vh;
  overflow: hidden;
  position: relative;
}

/* Frosted Sidebar (Desktop Collapsible + Mobile Drawer) */
.sidebar {
  width: 236px;
  background: var(--sidebar-bg);
  backdrop-filter: blur(24px) saturate(145%);
  -webkit-backdrop-filter: blur(24px) saturate(145%);
  border-right: 1px solid var(--border-subtle);
  display: flex;
  flex-direction: column;
  padding: 22px 16px;
  position: sticky;
  top: 0;
  height: 100vh;
  overflow-y: auto;
  overflow-x: hidden;
  flex-shrink: 0;
  z-index: 45;
  transition: width 240ms var(--ease), padding 240ms var(--ease), transform 250ms var(--ease);
}

.sidebar-collapse-btn {
  margin-left: auto;
  width: 28px;
  height: 28px;
  border-radius: 8px;
  border: 1px solid var(--border-subtle);
  background: var(--surface);
  color: var(--text-secondary);
  display: inline-grid;
  place-items: center;
  cursor: pointer;
  flex-shrink: 0;
  transition: background 160ms ease, color 160ms ease, transform 220ms var(--ease);
}
.sidebar-collapse-btn:hover { background: var(--surface-elevated); color: var(--text); }

.sidebar.collapsed {
  width: 76px;
  padding: 20px 12px;
}
.sidebar.collapsed .brand {
  flex-direction: column;
  gap: 10px;
  padding: 2px 0 14px;
  justify-content: center;
}
.sidebar.collapsed .brand-text,
.sidebar.collapsed .nav-section-label,
.sidebar.collapsed .nav-btn span,
.sidebar.collapsed .mode-switcher,
.sidebar.collapsed .sidebar-promo-details {
  display: none !important;
}
.sidebar.collapsed .sidebar-collapse-btn {
  margin-left: 0;
  transform: rotate(180deg);
}
.sidebar.collapsed .nav-btn {
  justify-content: center;
  padding: 11px 0;
}
.sidebar.collapsed .sidebar-promo {
  padding: 10px 8px;
}
.sidebar.collapsed #sidebarAuthBtn {
  padding: 8px 0;
  font-size: 11px;
}

.sidebar-backdrop {
  position: fixed;
  inset: 0;
  background: rgba(10, 11, 20, 0.62);
  backdrop-filter: blur(4px);
  z-index: 40;
  opacity: 0;
  pointer-events: none;
  transition: opacity 200ms ease;
}
.sidebar-backdrop.open { opacity: 1; pointer-events: auto; }

.brand {
  display: flex;
  align-items: center;
  gap: 11px;
  padding: 2px 6px 18px;
  margin-bottom: 10px;
}

.brand-shapes {
  display: flex;
  align-items: center;
  gap: 5px;
}
.shape-sq { width: 13px; height: 13px; border-radius: 3px; background: var(--sky); }
.shape-ci { width: 13px; height: 13px; border-radius: 50%; background: var(--purple); }
.shape-tr {
  width: 0; height: 0;
  border-top: 7px solid transparent;
  border-bottom: 7px solid transparent;
  border-left: 12px solid var(--orange);
}

.nav-section-label {
  font-size: 10px;
  font-weight: 700;
  letter-spacing: 0.09em;
  color: var(--text-muted);
  padding: 12px 12px 6px;
  text-transform: uppercase;
}

.nav-btn {
  display: flex;
  align-items: center;
  gap: 11px;
  width: 100%;
  padding: 10px 14px;
  border-radius: 13px;
  border: 1px solid transparent;
  background: transparent;
  color: var(--text-secondary);
  font-size: 13px;
  font-weight: 500;
  cursor: pointer;
  text-align: left;
  margin-bottom: 4px;
  transition: background 180ms ease, color 180ms ease, transform 150ms ease, box-shadow 180ms ease;
}
.nav-btn:hover {
  background: var(--surface-elevated);
  color: var(--text);
}
.nav-btn:active { transform: scale(0.975); }
.nav-btn.active {
  background: linear-gradient(135deg, #8283E8 0%, #6465C8 100%);
  color: #FFFFFF;
  font-weight: 600;
  border-color: rgba(255, 255, 255, 0.22);
  box-shadow: inset 0 1px 0 rgba(255, 255, 255, 0.34), 0 8px 20px rgba(100, 101, 200, 0.32);
}

.sidebar-promo {
  margin-top: auto;
  padding: 16px;
  border-radius: var(--radius-lg);
  background: var(--glass-card);
  border: 1px solid var(--glass-border);
  box-shadow: var(--glass-sheen);
  text-align: center;
}

/* Main & Topbar (Independent scroll container so Sidebar stays fixed) */
.main {
  flex: 1;
  min-width: 0;
  height: 100vh;
  overflow-y: auto;
  overflow-x: hidden;
  display: flex;
  flex-direction: column;
  padding-bottom: 84px;
}

.topbar {
  position: sticky;
  top: 0;
  z-index: 30;
  display: grid;
  grid-template-columns: auto minmax(220px, 420px) auto;
  align-items: center;
  gap: 16px;
  height: 66px;
  min-height: 66px;
  flex-shrink: 0;
  padding: 0 28px;
  background: rgba(24, 25, 38, 0.78);
  backdrop-filter: blur(22px) saturate(150%);
  -webkit-backdrop-filter: blur(22px) saturate(150%);
  border-bottom: 1px solid var(--border-subtle);
}
[data-theme="light"] .topbar { background: rgba(244, 245, 250, 0.84); }

.topbar-left, .topbar-right { display: flex; align-items: center; gap: 10px; min-width: 0; }
.topbar-right { justify-content: flex-end; }
.topbar-center { display: flex; justify-content: center; width: 100%; }

.portal-status-pill {
  display: inline-flex;
  align-items: center;
  gap: 7px;
  padding: 5px 12px;
  border-radius: 999px;
  font-size: 12px;
  font-weight: 600;
  background: rgba(124, 124, 230, 0.14);
  border: 1px solid rgba(124, 124, 230, 0.28);
  color: #B4B5FF;
  white-space: nowrap;
}
[data-theme="light"] .portal-status-pill { color: var(--lavender); }
.portal-status-dot {
  width: 6px;
  height: 6px;
  border-radius: 50%;
  background: #8B8DF2;
  box-shadow: 0 0 8px rgba(139, 141, 242, 0.8);
}

.search-box {
  display: flex;
  align-items: center;
  gap: 9px;
  background: rgba(255, 255, 255, 0.04);
  border: 1px solid rgba(255, 255, 255, 0.10);
  border-radius: 13px;
  padding: 0 12px;
  height: 40px;
  width: 100%;
  transition: border-color 180ms ease, background-color 180ms ease, box-shadow 180ms ease;
}
[data-theme="light"] .search-box {
  background: rgba(255, 255, 255, 0.85);
  border-color: rgba(30, 32, 54, 0.12);
}
.search-box:focus-within {
  border-color: rgba(124, 124, 230, 0.55);
  background: rgba(255, 255, 255, 0.07);
  box-shadow: 0 0 0 3px rgba(124, 124, 230, 0.14);
}
.search-box input {
  background: transparent;
  border: none;
  outline: none;
  color: var(--text);
  font-size: 13px;
  width: 100%;
}
.search-box input::placeholder { color: var(--text-muted); }

.lang-segment {
  display: inline-flex;
  align-items: center;
  padding: 3px;
  border-radius: 12px;
  background: rgba(255, 255, 255, 0.05);
  border: 1px solid rgba(255, 255, 255, 0.10);
  gap: 2px;
}
[data-theme="light"] .lang-segment {
  background: rgba(30, 32, 54, 0.06);
  border-color: rgba(30, 32, 54, 0.10);
}
.lang-seg-btn {
  border: none;
  background: transparent;
  color: var(--text-muted);
  font-size: 11.5px;
  font-weight: 700;
  padding: 6px 10px;
  border-radius: 9px;
  cursor: pointer;
  transition: background 160ms ease, color 160ms ease;
}
.lang-seg-btn:hover { color: var(--text); }
.lang-seg-btn.active {
  background: linear-gradient(135deg, #8A8BF2 0%, #6D6ED8 100%);
  color: #FFFFFF;
  box-shadow: inset 0 1px 0 rgba(255, 255, 255, 0.35), 0 4px 12px rgba(109, 110, 216, 0.35);
}

.kbd {
  font-size: 11px;
  color: var(--text-muted);
  background: rgba(255, 255, 255, 0.06);
  border: 1px solid rgba(255, 255, 255, 0.10);
  border-radius: 7px;
  padding: 3px 7px;
  font-family: 'JetBrains Mono', monospace;
  white-space: nowrap;
}

.content {
  padding: 24px 28px;
  max-width: 1320px;
  width: 100%;
  margin: 0 auto;
}

.page-enter { animation: cxPageEnter 240ms var(--ease) both; }
@keyframes cxPageEnter {
  from { opacity: 0; transform: translateY(7px); }
  to { opacity: 1; transform: translateY(0); }
}

/* Typography */
.eyebrow {
  font-size: 11px;
  font-weight: 600;
  letter-spacing: 0.07em;
  text-transform: uppercase;
  color: var(--text-muted);
}
.h1 {
  font-family: 'Plus Jakarta Sans', 'Inter', sans-serif;
  font-size: 28px;
  font-weight: 700;
  letter-spacing: -0.025em;
  margin: 0;
  color: var(--text);
}
.h2 {
  font-family: 'Plus Jakarta Sans', 'Inter', sans-serif;
  font-size: 16.5px;
  font-weight: 600;
  letter-spacing: -0.015em;
  margin: 0 0 8px;
  color: var(--text);
}
.h3 { font-size: 14px; font-weight: 600; margin: 0 0 4px; color: var(--text); }
.muted { color: var(--text-secondary); font-size: 13px; line-height: 1.5; }
.dim { color: var(--text-muted); font-size: 12px; }

/* 2-Column Main + Right Insights Rail (matching reference proportions) */
.dash-grid {
  display: grid;
  grid-template-columns: minmax(0, 1fr) 310px;
  gap: 22px;
  align-items: start;
}
.dash-mid-split {
  display: grid;
  grid-template-columns: minmax(0, 1fr) minmax(0, 1fr);
  gap: 18px;
  align-items: stretch;
}

/* Standard Grids */
.grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(260px, 1fr)); gap: 16px; }
.grid-4 { display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: 14px; }
.grid-2 { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 16px; }
.split-layout { display: grid; grid-template-columns: minmax(0, 1fr) 310px; gap: 20px; align-items: start; }

/* Frosted Glass Cards */
.card {
  background: var(--glass-card);
  backdrop-filter: blur(22px) saturate(145%);
  -webkit-backdrop-filter: blur(22px) saturate(145%);
  border: 1px solid var(--glass-border);
  border-radius: var(--radius-xl);
  padding: 20px;
  box-shadow: var(--glass-sheen), var(--shadow-sm);
  transition: transform 180ms var(--ease), border-color 180ms ease, background 180ms ease, box-shadow 180ms ease;
}
.card-solid {
  background: var(--surface-solid);
  border: 1px solid var(--glass-border);
  border-radius: var(--radius-xl);
  padding: 20px;
  box-shadow: var(--glass-sheen), var(--shadow-sm);
}
.card-elevated {
  background: var(--surface-elevated);
  border: 1px solid var(--border);
  border-radius: var(--radius);
  padding: 14px 16px;
}
.card-hover { cursor: pointer; }
.card-hover:hover {
  background: var(--glass-card-hover);
  border-color: var(--glass-border-strong);
  transform: translateY(-2px);
  box-shadow: var(--glass-sheen), var(--shadow-md);
}

/* Stitch-Inspired Frosted Hero Banner with Geometric Wireframes */
.ref-hero-card {
  position: relative;
  overflow: hidden;
  display: flex;
  flex-direction: column;
  align-items: flex-start;
  justify-content: center;
  gap: 14px;
  padding: 26px 28px;
  border-radius: 22px;
  background:
    radial-gradient(420px circle at 88% 22%, rgba(117, 118, 216, 0.24), transparent 62%),
    radial-gradient(360px circle at 76% 88%, rgba(56, 189, 248, 0.14), transparent 60%),
    linear-gradient(135deg, rgba(255, 255, 255, 0.085) 0%, rgba(255, 255, 255, 0.025) 100%);
  backdrop-filter: blur(24px) saturate(150%);
  -webkit-backdrop-filter: blur(24px) saturate(150%);
  border: 1px solid rgba(255, 255, 255, 0.13);
  box-shadow: var(--glass-sheen), var(--shadow-sm);
  margin-bottom: 18px;
}
.ref-hero-card::before {
  content: '';
  position: absolute;
  right: 88px;
  top: 22px;
  width: 118px;
  height: 118px;
  border-radius: 22px;
  border: 1.5px solid rgba(117, 180, 248, 0.18);
  transform: rotate(14deg);
  pointer-events: none;
}
.ref-hero-card::after {
  content: '';
  position: absolute;
  right: 22px;
  bottom: -24px;
  width: 104px;
  height: 104px;
  border-radius: 50%;
  border: 1.5px solid rgba(168, 130, 248, 0.20);
  pointer-events: none;
}
.hero-env-pill {
  display: inline-flex;
  align-items: center;
  gap: 8px;
  padding: 5px 13px;
  border-radius: 999px;
  background: rgba(255, 255, 255, 0.06);
  border: 1px solid rgba(255, 255, 255, 0.12);
  font-size: 11.5px;
  font-weight: 600;
  color: var(--text-secondary);
}
.hero-env-dot {
  width: 7px;
  height: 7px;
  border-radius: 50%;
  background: var(--sky);
  box-shadow: 0 0 9px rgba(69, 183, 248, 0.9);
}
.btn-white {
  background: #FFFFFF;
  color: #161826;
  border-color: #FFFFFF;
  font-weight: 700;
  box-shadow: 0 6px 18px rgba(0, 0, 0, 0.22);
}
.btn-white:hover:not(:disabled) {
  background: #F1F3FA;
  border-color: #F1F3FA;
  transform: translateY(-2px);
  box-shadow: 0 10px 24px rgba(0, 0, 0, 0.28);
}

/* Reference Top Activities Card (Vibrant Circular Badges) */
.activity-list { display: flex; flex-direction: column; gap: 14px; margin-top: 14px; }
.activity-row {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
  padding: 8px 10px;
  margin: 0 -10px;
  border-radius: 14px;
  background: transparent;
  border: none;
  color: var(--text);
  cursor: pointer;
  text-align: left;
  transition: background-color 160ms ease, transform 150ms ease;
}
.activity-row:hover { background: rgba(255, 255, 255, 0.06); transform: translateX(2px); }
[data-theme="light"] .activity-row:hover { background: rgba(30, 32, 54, 0.04); }
.activity-circle {
  width: 44px;
  height: 44px;
  border-radius: 50%;
  display: grid;
  place-items: center;
  font-size: 11.5px;
  font-weight: 700;
  color: #FFFFFF;
  flex-shrink: 0;
  box-shadow: inset 0 1px 0 rgba(255, 255, 255, 0.4), 0 6px 14px rgba(0, 0, 0, 0.25);
}

/* Vibrant Geometric Cards (Stitch Pink & Cyan-Blue Spec) */
.vivid-stack { display: flex; flex-direction: column; gap: 16px; }
.vivid-card {
  position: relative;
  overflow: hidden;
  border-radius: 22px;
  padding: 22px 22px 20px;
  min-height: 178px;
  display: flex;
  flex-direction: column;
  justify-content: space-between;
  gap: 12px;
  cursor: pointer;
  border: 1px solid rgba(255, 255, 255, 0.30);
  box-shadow: inset 0 1px 0 rgba(255, 255, 255, 0.48), 0 14px 32px rgba(0, 0, 0, 0.28);
  transition: transform 200ms var(--ease), box-shadow 200ms ease;
}
.vivid-card:hover {
  transform: translateY(-3px);
  box-shadow: inset 0 1px 0 rgba(255, 255, 255, 0.62), 0 20px 40px rgba(0, 0, 0, 0.38);
}
.vivid-card:active { transform: scale(0.985); }
.vivid-pink {
  background: linear-gradient(135deg, #FBC2D9 0%, #F472B6 100%);
  color: #1D1222;
}
.vivid-sky {
  background: linear-gradient(135deg, #38BDF8 0%, #3B82F6 100%);
  color: #FFFFFF;
}
/* Decorative subtle geometric accents matching Stitch cards */
.vivid-card::before {
  content: '';
  position: absolute;
  right: 26px;
  top: 14px;
  width: 62px;
  height: 62px;
  border-radius: 16px;
  background: rgba(255, 255, 255, 0.22);
  transform: rotate(45deg);
  pointer-events: none;
}
.vivid-card::after {
  content: '';
  position: absolute;
  right: -28px;
  bottom: -36px;
  width: 126px;
  height: 126px;
  border-radius: 50%;
  border: 3px solid rgba(255, 255, 255, 0.32);
  pointer-events: none;
}
.vivid-badge {
  display: inline-flex;
  align-items: center;
  padding: 5px 11px;
  border-radius: 999px;
  font-size: 10.5px;
  font-weight: 800;
  letter-spacing: 0.06em;
  text-transform: uppercase;
  background: rgba(255, 255, 255, 0.26);
  backdrop-filter: blur(8px);
}
.vivid-pink .vivid-badge { background: rgba(29, 18, 34, 0.10); color: #2D1B33; }
.vivid-sky .vivid-badge { background: rgba(255, 255, 255, 0.22); color: #FFFFFF; }
.vivid-icon-circle {
  width: 34px;
  height: 34px;
  border-radius: 50%;
  display: grid;
  place-items: center;
  background: rgba(255, 255, 255, 0.24);
  backdrop-filter: blur(8px);
  position: relative;
  z-index: 1;
}
.vivid-pink .vivid-icon-circle { background: rgba(29, 18, 34, 0.12); color: #1D1222; }
.vivid-sky .vivid-icon-circle { background: rgba(255, 255, 255, 0.24); color: #FFFFFF; }
.vivid-card-title {
  font-family: 'Plus Jakarta Sans', 'Inter', sans-serif;
  font-size: 20px;
  font-weight: 800;
  letter-spacing: -0.025em;
  margin-bottom: 4px;
  position: relative;
  z-index: 1;
}
.vivid-card-desc {
  font-size: 12.5px;
  line-height: 1.45;
  opacity: 0.86;
  max-width: 92%;
  position: relative;
  z-index: 1;
}
.vivid-card-footer {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
  margin-top: 4px;
  position: relative;
  z-index: 1;
}
.vivid-cta {
  font-size: 13px;
  font-weight: 700;
  display: inline-flex;
  align-items: center;
  gap: 6px;
}
.vivid-count-pill {
  padding: 4px 10px;
  border-radius: 999px;
  font-size: 11px;
  font-weight: 700;
  background: rgba(255, 255, 255, 0.26);
}
.vivid-pink .vivid-count-pill { background: rgba(255, 255, 255, 0.42); color: #1D1222; }
.vivid-sky .vivid-count-pill { background: rgba(255, 255, 255, 0.24); color: #FFFFFF; }

/* Right Rail Reports & Donut Card */
.right-rail { display: flex; flex-direction: column; gap: 18px; }
.donut-wrap {
  position: relative;
  width: 144px;
  height: 144px;
  margin: 8px auto 16px;
  display: grid;
  place-items: center;
}
.donut-center {
  position: absolute;
  font-family: 'Plus Jakarta Sans', 'Inter', sans-serif;
  font-size: 26px;
  font-weight: 800;
  color: var(--text);
}
.legend-list { display: flex; flex-direction: column; gap: 10px; }
.legend-row {
  display: flex;
  align-items: center;
  justify-content: space-between;
  font-size: 13px;
}
.legend-dot { width: 8px; height: 8px; border-radius: 50%; flex-shrink: 0; }

/* Action Tiles for Play Hub */
.action-tile {
  display: flex;
  flex-direction: column;
  gap: 10px;
  padding: 18px;
  background: var(--glass-card);
  backdrop-filter: blur(22px) saturate(145%);
  -webkit-backdrop-filter: blur(22px) saturate(145%);
  border: 1px solid var(--glass-border);
  border-top: 2px solid var(--tile-accent, var(--lavender));
  border-radius: var(--radius-lg);
  box-shadow: var(--glass-sheen), var(--shadow-sm);
  cursor: pointer;
  text-align: left;
  transition: transform 180ms var(--ease), border-color 180ms ease, background 180ms ease;
}
.action-tile:hover { background: var(--glass-card-hover); transform: translateY(-2px); }
.action-tile-head { display: flex; align-items: center; justify-content: space-between; }
.action-tile-kicker { font-size: 10.5px; font-weight: 700; letter-spacing: 0.08em; text-transform: uppercase; color: var(--tile-accent, var(--sky)); }
.action-tile-ico { color: var(--tile-accent, var(--sky)); }
.action-tile-title { font-family: 'Plus Jakarta Sans', 'Inter', sans-serif; font-size: 15px; font-weight: 700; color: var(--text); }
.action-tile-sub { font-size: 12px; color: var(--text-muted); }
.tile-coral { --tile-accent: var(--sky); }
.tile-amber { --tile-accent: var(--orange); }
.tile-violet { --tile-accent: var(--purple); }
.tile-green { --tile-accent: var(--green); }

/* Empty State */
.empty-state {
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  text-align: center;
  padding: 36px 24px;
  background: var(--glass-card);
  backdrop-filter: blur(22px);
  -webkit-backdrop-filter: blur(22px);
  border: 1px solid var(--glass-border);
  border-radius: var(--radius-xl);
  box-shadow: var(--glass-sheen), var(--shadow-sm);
}
.empty-art {
  width: 52px;
  height: 52px;
  border-radius: 14px;
  background: var(--lavender-soft);
  color: var(--lavender);
  display: grid;
  place-items: center;
  margin-bottom: 14px;
}

/* Course Card */
.course-card { padding: 0; overflow: hidden; display: flex; flex-direction: column; }
.course-cover {
  height: 82px;
  padding: 12px 16px;
  display: flex;
  align-items: flex-start;
  justify-content: space-between;
  background: rgba(255, 255, 255, 0.05);
  border-bottom: 1px solid var(--border-subtle);
  border-top: 3px solid var(--course-accent, var(--sky));
}
.course-body { padding: 16px; flex: 1; display: flex; flex-direction: column; }

/* Pills & Buttons */
.row { display: flex; align-items: center; gap: 8px; flex-wrap: wrap; }
.space-between { display: flex; align-items: center; justify-content: space-between; gap: 10px; flex-wrap: wrap; }

.pill {
  display: inline-flex;
  align-items: center;
  gap: 5px;
  padding: 4px 10px;
  border-radius: 999px;
  font-size: 11px;
  font-weight: 600;
  background: var(--lavender-soft);
  color: #B4B5FF;
}
[data-theme="light"] .pill { color: var(--lavender); }
.pill-orange { background: var(--orange-soft); color: var(--orange); }
.pill-info { background: var(--sky-soft); color: var(--sky); }
.pill-success { background: var(--green-soft); color: var(--green); }
.pill-error { background: var(--error-soft); color: var(--error); }
.pill-warning { background: var(--orange-soft); color: var(--orange); }
.pill-muted { background: var(--surface-elevated); color: var(--text-secondary); border: 1px solid var(--border-subtle); }

.btn {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  gap: 7px;
  min-height: 38px;
  padding: 8px 15px;
  border-radius: 12px;
  border: 1px solid var(--glass-border);
  background: var(--surface-elevated);
  color: var(--text);
  font-size: 13px;
  font-weight: 600;
  cursor: pointer;
  text-decoration: none;
  box-shadow: var(--glass-sheen);
  transition: transform 160ms var(--ease), background 180ms ease, border-color 180ms ease, box-shadow 180ms ease;
}
.btn:hover:not(:disabled) {
  background: var(--surface-hover);
  border-color: var(--glass-border-strong);
  transform: translateY(-1.5px);
}
.btn:active:not(:disabled) { transform: scale(0.97); }
.btn:disabled, .btn.is-loading { opacity: 0.62; cursor: not-allowed; pointer-events: none; }

.btn-primary {
  background: linear-gradient(135deg, #8384EA 0%, #6364C7 100%);
  border-color: rgba(255, 255, 255, 0.24);
  color: #FFFFFF;
  box-shadow: inset 0 1px 0 rgba(255, 255, 255, 0.36), 0 8px 20px rgba(100, 101, 200, 0.32);
}
.btn-primary:hover:not(:disabled) {
  background: linear-gradient(135deg, #8F90F0 0%, #6F70D6 100%);
  transform: translateY(-2px);
  box-shadow: inset 0 1px 0 rgba(255, 255, 255, 0.44), 0 12px 26px rgba(100, 101, 200, 0.42);
}
.btn-orange {
  background: linear-gradient(135deg, #FB923C 0%, var(--orange) 100%);
  border-color: rgba(255, 255, 255, 0.24);
  color: #FFFFFF;
}
.btn-success { background: var(--green-soft); border-color: rgba(34, 197, 94, 0.35); color: var(--green); }
.btn-danger { background: var(--error-soft); border-color: rgba(244, 107, 122, 0.35); color: var(--error); }
.btn-sm { min-height: 32px; padding: 5px 12px; font-size: 12px; border-radius: 10px; }
.btn-icon { width: 38px; height: 38px; min-height: 38px; padding: 0; border-radius: 12px; }

.btn-spinner {
  width: 13px; height: 13px; border: 2px solid currentColor; border-right-color: transparent;
  border-radius: 50%; display: inline-block; animation: cxSpin 650ms linear infinite;
}
@keyframes cxSpin { to { transform: rotate(360deg); } }

/* Forms & Tables */
.field { display: flex; flex-direction: column; gap: 6px; margin-bottom: 13px; }
.field label { font-size: 12px; font-weight: 600; color: var(--text-secondary); }
.field input, .field select, .field textarea {
  width: 100%;
  padding: 10px 12px;
  border-radius: 11px;
  border: 1px solid var(--border);
  background: rgba(18, 19, 30, 0.55);
  color: var(--text);
  font-family: inherit;
  font-size: 13px;
  outline: none;
  transition: border-color 160ms ease, box-shadow 160ms ease;
}
[data-theme="light"] .field input, [data-theme="light"] .field select, [data-theme="light"] .field textarea {
  background: #FFFFFF;
}
.field input:focus, .field select:focus, .field textarea:focus {
  border-color: var(--lavender);
  box-shadow: 0 0 0 3px var(--lavender-soft);
}

.input-with-action { position: relative; display: flex; align-items: center; }
.input-with-action input { padding-right: 42px; }
.input-action-btn {
  position: absolute; right: 6px; background: transparent; border: none; color: var(--text-muted);
  cursor: pointer; padding: 6px; border-radius: 8px; display: inline-flex; align-items: center; justify-content: center;
}
.input-action-btn:hover { color: var(--text); background: var(--surface-elevated); }

.editor-toolbar {
  display: flex; align-items: center; gap: 4px; padding: 6px 8px;
  background: var(--surface-elevated); border: 1px solid var(--border); border-bottom: none;
  border-radius: 11px 11px 0 0; flex-wrap: wrap;
}
.editor-toolbar button {
  background: transparent; border: none; color: var(--text-secondary);
  border-radius: 6px; padding: 4px 8px; font-size: 12px; font-weight: 600; cursor: pointer;
}
.editor-toolbar button:hover { background: var(--surface-hover); color: var(--text); }

.table-wrap {
  width: 100%; overflow-x: auto; background: var(--surface-solid);
  border: 1px solid var(--border); border-radius: 14px;
}
table.data-table { width: 100%; border-collapse: collapse; font-size: 13px; }
table.data-table th {
  text-align: left; padding: 11px 14px; font-size: 11px; font-weight: 600;
  text-transform: uppercase; letter-spacing: 0.06em; color: var(--text-muted);
  background: rgba(255, 255, 255, 0.04); border-bottom: 1px solid var(--border); white-space: nowrap;
}
table.data-table td { padding: 12px 14px; border-bottom: 1px solid var(--border-subtle); vertical-align: middle; }
table.data-table tr:last-child td { border-bottom: none; }
table.data-table tbody tr:hover td { background: rgba(117, 118, 216, 0.07); }

/* Progress & Tabs */
.progress-track { height: 6px; width: 100%; border-radius: 999px; background: rgba(255, 255, 255, 0.10); overflow: hidden; }
.progress-fill { height: 100%; border-radius: 999px; background: linear-gradient(90deg, var(--sky), var(--lavender)); transition: width 320ms var(--ease); }

.tabs { display: flex; gap: 6px; flex-wrap: wrap; border-bottom: 1px solid var(--border-subtle); padding-bottom: 10px; margin-bottom: 18px; }
.tab-pill {
  padding: 7px 13px; border-radius: 10px; border: 1px solid transparent; background: transparent;
  color: var(--text-secondary); font-size: 12.5px; font-weight: 600; cursor: pointer;
  transition: background 160ms ease, color 160ms ease;
}
.tab-pill:hover { color: var(--text); background: var(--surface-elevated); }
.tab-pill.active { background: var(--lavender-soft); color: #C5C6FF; border-color: rgba(117, 118, 216, 0.35); }
[data-theme="light"] .tab-pill.active { color: var(--lavender); }

/* Unified CloudeX Refined Tactile Quiz Engine */
.tactile-quiz-shell {
  max-width: 720px; margin: 0 auto; display: flex; flex-direction: column; gap: 16px;
}
.tactile-topbar {
  display: flex; align-items: center; gap: 12px; padding: 11px 14px;
  border-radius: 16px; background: var(--glass-surface);
  backdrop-filter: blur(18px); -webkit-backdrop-filter: blur(18px);
  border: 1px solid var(--border); box-shadow: var(--shadow-sm);
}
.tactile-close-btn {
  width: 36px; height: 36px; border-radius: 10px; border: 1px solid var(--border);
  background: var(--surface-elevated); color: var(--text-muted);
  display: inline-flex; align-items: center; justify-content: center; cursor: pointer;
  font-weight: 800; font-size: 16px; flex-shrink: 0; transition: all 120ms ease;
}
.tactile-close-btn:hover { color: var(--text); border-color: var(--lavender); }
.tactile-progress-track {
  flex: 1; height: 8px; border-radius: 999px; background: rgba(148,163,184,0.18);
  overflow: hidden; position: relative;
}
.tactile-progress-fill {
  height: 100%; border-radius: 999px; background: linear-gradient(90deg, var(--lavender), var(--sky));
  transition: width 320ms var(--ease); min-width: 14px;
}
.tactile-stat-group { display: flex; align-items: center; gap: 10px; flex-shrink: 0; font-weight: 800; font-size: 13px; }
.tactile-stat-streak { color: var(--amber); display: inline-flex; align-items: center; gap: 4px; }
.tactile-stat-hearts { color: var(--error); display: inline-flex; align-items: center; gap: 4px; }
.tactile-topic-row { display: flex; align-items: center; justify-content: space-between; gap: 10px; flex-wrap: wrap; }
.tactile-topic-pill {
  display: inline-flex; align-items: center; gap: 6px; padding: 5px 12px; border-radius: 999px;
  background: var(--surface-elevated); border: 1px solid var(--border);
  font-size: 11px; font-weight: 700; letter-spacing: 0.05em; text-transform: uppercase; color: var(--text-muted);
}
.tactile-xp-pill {
  display: inline-flex; align-items: center; gap: 5px; padding: 5px 11px; border-radius: 999px;
  background: var(--lavender-soft); color: #C5C6FF; border: 1px solid rgba(117, 118, 216, 0.30);
  font-size: 11.5px; font-weight: 800;
}
[data-theme="light"] .tactile-xp-pill { color: var(--lavender); }
.tactile-speech-bubble {
  padding: 18px 20px; border-radius: 16px; background: var(--glass-surface);
  border: 1px solid var(--border); box-shadow: var(--glass-sheen);
  font-size: 15.5px; line-height: 1.6; font-weight: 500;
}

/* Quiz Options & Matching (Refined CloudeX Tactile Cards) */
.option-btn {
  width: 100%; text-align: left; padding: 14px 16px; border-radius: 14px;
  border: 1.5px solid var(--border); border-bottom: 3px solid rgba(0,0,0,0.28);
  background: var(--surface-elevated); color: var(--text);
  margin-bottom: 10px; cursor: pointer; display: flex; align-items: center; gap: 12px;
  font-size: 14.5px; font-weight: 600; transition: transform 100ms ease, border-color 140ms ease, background 140ms ease;
}
[data-theme="light"] .option-btn { background: #ffffff; border-color: #e2e8f0; border-bottom-color: #cbd5e1; color: #1e293b; }
.option-btn:hover { border-color: var(--lavender); }
.option-btn:active { transform: translateY(1.5px); border-bottom-width: 1.5px; }
.option-btn.selected {
  border-color: var(--lavender); border-bottom-color: #5b5cc4;
  background: var(--lavender-soft); color: var(--text);
}
.option-btn.correct {
  border-color: #10b981; border-bottom-color: #059669;
  background: rgba(16, 185, 129, 0.14); color: #6ee7b7;
}
[data-theme="light"] .option-btn.correct { background: #ecfdf5; color: #065f46; }
.option-btn.wrong {
  border-color: #f43f5e; border-bottom-color: #e11d48;
  background: rgba(244, 63, 94, 0.14); color: #fda4af;
}
[data-theme="light"] .option-btn.wrong { background: #fff1f2; color: #9f1239; }
.opt-num-badge {
  width: 28px; height: 28px; border-radius: 9px; background: var(--surface);
  color: var(--text-muted); font-size: 12.5px; font-weight: 800;
  display: inline-flex; align-items: center; justify-content: center; flex-shrink: 0;
}
[data-theme="light"] .opt-num-badge { background: #f1f5f9; color: #64748b; }
.option-btn.selected .opt-num-badge { background: var(--lavender); color: #ffffff; }
.option-btn.correct .opt-num-badge { background: #10b981; color: #ffffff; }
.option-btn.wrong .opt-num-badge { background: #f43f5e; color: #ffffff; }
.radio-dot { width: 20px; height: 20px; border-radius: 50%; border: 1.5px solid var(--border); flex-shrink: 0; margin-left: auto; display: inline-flex; align-items: center; justify-content: center; font-size: 11px; font-weight: 800; }
.option-btn.selected .radio-dot { border-color: var(--lavender); background: var(--lavender); color: #ffffff; }
.option-btn.correct .radio-dot { border-color: #10b981; background: #10b981; color: #ffffff; }
.option-btn.wrong .radio-dot { border-color: #f43f5e; background: #f43f5e; color: #ffffff; }

.tactile-cta-btn {
  width: 100%; height: 46px; border-radius: 12px; border: 1px solid rgba(117,118,216,0.5);
  border-bottom: 3px solid #5354b8; background: var(--lavender); color: #ffffff;
  font-size: 14px; font-weight: 800; letter-spacing: 0.03em;
  cursor: pointer; display: inline-flex; align-items: center; justify-content: center; gap: 8px;
  transition: transform 90ms ease, filter 120ms ease;
}
.tactile-cta-btn:hover { filter: brightness(1.06); }
.tactile-cta-btn:active { transform: translateY(1.5px); border-bottom-width: 1.5px; }
.tactile-cta-btn.success { background: #10b981; border-color: #059669; border-bottom-color: #047857; }
.tactile-cta-btn.danger { background: #f43f5e; border-color: #e11d48; border-bottom-color: #be123c; }
.tactile-feedback-drawer {
  padding: 16px 18px; border-radius: 16px; border: 1.5px solid rgba(16, 185, 129, 0.45);
  background: rgba(16, 185, 129, 0.12); display: flex; flex-direction: column; gap: 10px;
}
[data-theme="light"] .tactile-feedback-drawer { background: #ecfdf5; color: #065f46; }
.tactile-feedback-drawer.wrong { border-color: rgba(244, 63, 94, 0.45); background: rgba(244, 63, 94, 0.12); }
[data-theme="light"] .tactile-feedback-drawer.wrong { background: #fff1f2; color: #9f1239; }

.match-grid { display: grid; grid-template-columns: 1fr 1fr; gap: 14px; }
.match-node {
  padding: 13px 14px; border-radius: 14px; border: 1.5px solid var(--border);
  border-bottom: 3px solid rgba(0,0,0,0.28); background: var(--surface-elevated);
  display: flex; align-items: center; justify-content: space-between;
  gap: 8px; cursor: pointer; font-size: 13.5px; font-weight: 600; margin-bottom: 10px;
  transition: transform 100ms ease, border-color 140ms ease;
}
[data-theme="light"] .match-node { background: #ffffff; border-color: #e2e8f0; border-bottom-color: #cbd5e1; color: #1e293b; }
.match-node:active { transform: translateY(1.5px); border-bottom-width: 1.5px; }
.match-node.active { border-color: var(--lavender); border-bottom-color: #5b5cc4; background: var(--lavender-soft); }
.match-dot { width: 10px; height: 10px; border-radius: 50%; border: 2px solid var(--sky); flex-shrink: 0; }
.match-dot.filled { background: #10b981; border-color: #10b981; }

/* Quiz Type Studio (Playable Template Picker) */
.qts-layout { display: grid; grid-template-columns: 340px 1fr; gap: 18px; align-items: start; }
.qts-list { max-height: 560px; overflow-y: auto; display: flex; flex-direction: column; gap: 6px; padding-right: 4px; }
.qts-row {
  display: flex; align-items: center; justify-content: space-between; gap: 10px;
  padding: 10px 12px; border-radius: 12px; border: 1px solid var(--border);
  background: var(--surface-elevated); cursor: pointer; transition: border-color 140ms ease, background 140ms ease;
}
.qts-row:hover { border-color: var(--lavender); }
.qts-row.active { border-color: var(--lavender); background: var(--lavender-soft); }
.qts-cart-bar {
  display: flex; align-items: center; justify-content: space-between; gap: 12px; flex-wrap: wrap;
  padding: 12px 16px; border-radius: 14px; background: var(--glass-surface);
  border: 1px solid rgba(117, 118, 216, 0.35); margin-bottom: 16px;
}
@media (max-width: 960px) { .qts-layout { grid-template-columns: 1fr; } .qts-list { max-height: 300px; } }

/* Generic Smooth Quiz Animations & 2D SVG / Canvas 2D / 3D Three.js Stage */
@keyframes cxQuizFadeSlide {
  from { opacity: 0; transform: translateY(10px); }
  to { opacity: 1; transform: translateY(0); }
}
@keyframes cxCorrectPop {
  0% { transform: scale(1); }
  45% { transform: scale(1.018); }
  100% { transform: scale(1); }
}
@keyframes cxWrongShake {
  0%, 100% { transform: translateX(0); }
  25% { transform: translateX(-5px); }
  75% { transform: translateX(5px); }
}
@keyframes cxSvgFlow {
  to { stroke-dashoffset: -36; }
}
.tactile-quiz-shell > * { animation: cxQuizFadeSlide 240ms var(--ease) both; }
.option-btn { animation: cxQuizFadeSlide 220ms var(--ease) both; }
.option-btn:nth-child(2) { animation-delay: 40ms; }
.option-btn:nth-child(3) { animation-delay: 80ms; }
.option-btn:nth-child(4) { animation-delay: 120ms; }
.option-btn.correct { animation: cxCorrectPop 280ms var(--ease); }
.option-btn.wrong { animation: cxWrongShake 260ms ease; }
.svg-flow-path { stroke-dasharray: 8 6; animation: cxSvgFlow 1.2s linear infinite; }

.sim-stage {
  border-radius: 14px; border: 1px solid var(--border); background: var(--surface-solid);
  overflow: hidden; margin-top: 12px;
}
.sim-stage-head {
  display: flex; align-items: center; justify-content: space-between; gap: 8px;
  padding: 8px 12px; border-bottom: 1px solid var(--border); font-size: 11.5px;
  background: var(--surface-elevated);
}
.sim-stage-body {
  width: 100%; height: 220px; position: relative; display: flex; align-items: center; justify-content: center;
}
.sim-stage-body canvas { width: 100%; height: 100%; display: block; cursor: grab; }
.sim-stage-body canvas:active { cursor: grabbing; }

/* Google-Stitch-Style All-Screens Pre-Publish Storyboard & Bulk Edit Board */
.stitch-board-wrap {
  background-image: radial-gradient(rgba(148, 163, 184, 0.16) 1px, transparent 1px);
  background-size: 20px 20px;
  border-radius: 20px; border: 1px solid var(--border); padding: 18px;
}
.stitch-board-bar {
  position: sticky; top: 12px; z-index: 25;
  display: flex; align-items: center; justify-content: space-between; gap: 12px; flex-wrap: wrap;
  padding: 12px 16px; border-radius: 16px; margin-bottom: 18px;
  background: var(--glass-modal); backdrop-filter: blur(22px); -webkit-backdrop-filter: blur(22px);
  border: 1px solid var(--glass-border-strong); box-shadow: var(--shadow-md);
}
.stitch-board-grid {
  display: grid; grid-template-columns: repeat(auto-fill, minmax(360px, 1fr));
  gap: 24px; align-items: start;
}
.stitch-frame-col { display: flex; flex-direction: column; gap: 8px; }
.stitch-frame-meta {
  display: flex; align-items: center; justify-content: space-between; gap: 8px; padding: 0 6px;
}
.stitch-screen-card {
  border-radius: 28px; border: 2px solid var(--glass-border-strong);
  background: var(--bg); overflow: hidden;
  box-shadow: 0 18px 44px rgba(0, 0, 0, 0.34), inset 0 1px 0 rgba(255, 255, 255, 0.08);
  display: flex; flex-direction: column; padding: 14px; gap: 12px;
  transition: border-color 160ms ease, transform 160ms ease;
}
.stitch-screen-card:hover { border-color: var(--lavender); transform: translateY(-2px); }
.stitch-screen-card .tactile-topbar { padding: 8px 10px; border-radius: 14px; }
.stitch-screen-card .tactile-close-btn { width: 28px; height: 28px; font-size: 13px; border-radius: 8px; }
.stitch-screen-card .tactile-speech-bubble { padding: 13px 14px; font-size: 13.5px; }
.stitch-screen-card .option-btn { padding: 10px 12px; margin-bottom: 7px; font-size: 13px; border-radius: 12px; }
.stitch-screen-card .opt-num-badge { width: 24px; height: 24px; font-size: 11px; border-radius: 7px; }
.stitch-screen-card .sim-stage-body { height: 155px; }
.stitch-screen-card .tactile-cta-btn { height: 40px; font-size: 12.5px; border-radius: 11px; }
.stitch-screen-head {
  display: flex; align-items: center; justify-content: space-between; gap: 8px;
  padding: 10px 14px; border-bottom: 1px solid var(--border);
  background: var(--surface-solid);
}
.stitch-screen-body {
  padding: 14px; display: flex; flex-direction: column; gap: 10px;
}
.stitch-opt-row {
  display: flex; align-items: center; gap: 8px; padding: 7px 9px;
  border-radius: 11px; border: 1px solid var(--border); background: var(--surface-solid);
}
.stitch-opt-row.is-correct {
  border-color: rgba(16, 185, 129, 0.55); background: rgba(16, 185, 129, 0.10);
}
.stitch-opt-row input[type="text"] {
  flex: 1; background: transparent; border: none; color: var(--text); font-size: 12.5px; outline: none;
}
.stitch-add-card {
  min-height: 280px; border-radius: 22px; border: 2px dashed var(--border);
  display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 8px;
  cursor: pointer; color: var(--text-muted); background: rgba(117, 118, 216, 0.04);
  transition: border-color 150ms ease, background 150ms ease;
}
.stitch-add-card:hover { border-color: var(--lavender); background: var(--lavender-soft); color: var(--text); }

/* Clean Collapsible Sidebar Group */
.nav-more { margin-top: 6px; }
.nav-more summary {
  list-style: none; cursor: pointer; display: flex; align-items: center; justify-content: space-between;
  padding: 8px 12px; border-radius: 10px; font-size: 12px; font-weight: 600; color: var(--text-muted);
  transition: background 140ms ease, color 140ms ease;
}
.nav-more summary::-webkit-details-marker { display: none; }
.nav-more summary:hover { background: var(--surface-elevated); color: var(--text); }
.nav-more[open] summary .nav-more-caret { transform: rotate(180deg); }
.nav-more-caret { transition: transform 160ms ease; font-size: 11px; }
.sidebar.collapsed .nav-more summary span { display: none; }
.clean-select {
  padding: 7px 10px; border-radius: 10px; border: 1px solid var(--border);
  background: var(--surface-solid); color: var(--text); font-size: 12.5px; font-weight: 600;
  outline: none; cursor: pointer;
}
.clean-select:focus { border-color: var(--lavender); }
@media (prefers-reduced-motion: reduce) {
  .tactile-quiz-shell > *, .option-btn, .svg-flow-path { animation: none !important; transition: none !important; }
}

.dropzone {
  border: 1.5px dashed var(--glass-border-strong); border-radius: var(--radius-xl);
  padding: 36px 22px; text-align: center; background: var(--surface); cursor: pointer;
  transition: border-color 180ms ease, background 180ms ease;
}
.dropzone:hover, .dropzone.dragover { border-color: var(--sky); background: var(--sky-soft); }

/* Modals & Toast */
.modal-backdrop {
  position: fixed; inset: 0; background: rgba(10, 11, 20, 0.72);
  backdrop-filter: blur(10px); -webkit-backdrop-filter: blur(10px);
  display: flex; align-items: center; justify-content: center; padding: 16px; z-index: 80;
}
.modal-backdrop.hidden { display: none; }
.modal {
  width: 100%; max-width: 480px; background: var(--glass-modal);
  backdrop-filter: blur(24px); -webkit-backdrop-filter: blur(24px);
  border: 1px solid var(--glass-border-strong); border-radius: 20px; padding: 22px;
  max-height: 90vh; overflow-y: auto; box-shadow: var(--glass-sheen), var(--shadow-md);
  animation: cxModalIn 200ms var(--ease) both;
}
@keyframes cxModalIn {
  from { opacity: 0; transform: scale(0.96) translateY(8px); }
  to { opacity: 1; transform: scale(1) translateY(0); }
}

.alert-box { padding: 10px 12px; border-radius: 10px; font-size: 12.5px; font-weight: 500; margin-bottom: 12px; border: 1px solid transparent; }
.alert-error { background: var(--error-soft); color: var(--error); border-color: rgba(244, 107, 122, 0.35); }
.alert-success { background: var(--green-soft); color: var(--green); border-color: rgba(34, 197, 94, 0.35); }

.toast {
  position: fixed; bottom: 84px; left: 50%; transform: translateX(-50%);
  background: var(--glass-modal); backdrop-filter: blur(18px); color: var(--text);
  border: 1px solid var(--glass-border-strong); padding: 9px 18px; border-radius: 999px;
  font-size: 12.5px; font-weight: 600; z-index: 95; box-shadow: var(--shadow-md);
}
.toast-success { border-color: var(--green); color: var(--green); }
.toast-error { border-color: var(--error); color: var(--error); }

.hidden { display: none !important; }

/* Responsive */
.mobile-menu-btn { display: none; }
.mobile-nav {
  display: none; position: fixed;
  bottom: calc(12px + env(safe-area-inset-bottom));
  left: 14px; right: 14px; max-width: 440px; margin: 0 auto;
  background: var(--glass-modal); backdrop-filter: blur(24px); -webkit-backdrop-filter: blur(24px);
  border: 1px solid var(--glass-border-strong);
  border-radius: 999px; padding: 6px;
  box-shadow: 0 14px 36px rgba(0, 0, 0, 0.36), inset 0 1px 0 rgba(255, 255, 255, 0.14);
  z-index: 45; justify-content: space-between; align-items: center; gap: 4px;
}
[data-theme="light"] .mobile-nav {
  background: rgba(255, 255, 255, 0.88);
  border-color: rgba(15, 23, 42, 0.10);
  box-shadow: 0 12px 32px rgba(15, 23, 42, 0.14), inset 0 1px 0 rgba(255, 255, 255, 0.9);
}
.mobile-nav button {
  flex: 1; min-height: 44px;
  background: none; border: none; color: var(--text-muted); font-size: 10.5px; font-weight: 700;
  display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 2px;
  cursor: pointer; padding: 6px 8px; border-radius: 999px;
  transition: background 180ms var(--ease), color 180ms var(--ease), transform 120ms ease;
}
.mobile-nav button:active { transform: scale(0.95); }
.mobile-nav button .ico { width: 18px; height: 18px; }
.mobile-nav button.active {
  color: #FFFFFF; background: var(--lavender);
  box-shadow: 0 4px 14px rgba(117, 118, 216, 0.42);
}

@media (max-width: 1120px) {
  .dash-grid, .split-layout { grid-template-columns: 1fr; }
  .grid-4 { grid-template-columns: repeat(2, minmax(0, 1fr)); }
}
@media (max-width: 820px) {
  html, body { height: auto; overflow-y: auto; overflow-x: hidden; }
  .app-shell { height: auto; min-height: 100vh; overflow: visible; }
  .main { height: auto; min-height: 100vh; overflow: visible; }
  .sidebar, .sidebar.collapsed { position: fixed; left: 0; top: 0; bottom: 0; transform: translateX(-105%); width: 268px; padding: 22px 16px; }
  .sidebar.open { transform: translateX(0); box-shadow: var(--shadow-md); }
  .sidebar-collapse-btn { display: none; }
  .sidebar.collapsed .brand { flex-direction: row; justify-content: flex-start; }
  .sidebar.collapsed .brand-text,
  .sidebar.collapsed .nav-section-label,
  .sidebar.collapsed .nav-btn span,
  .sidebar.collapsed .sidebar-promo-details { display: block !important; }
  .sidebar.collapsed .nav-btn { justify-content: flex-start; padding: 10px 14px; }
  .mobile-menu-btn { display: inline-flex; border-radius: 999px; }
  .mobile-nav { display: flex; }
  .topbar {
    display: flex; justify-content: space-between; align-items: center; gap: 8px;
    position: sticky; top: 10px; z-index: 40;
    margin: 10px 12px 0; padding: 0 10px; min-height: 54px; height: 54px;
    border-radius: 999px; border: 1px solid var(--glass-border-strong);
    box-shadow: 0 10px 28px rgba(0, 0, 0, 0.28), inset 0 1px 0 rgba(255, 255, 255, 0.10);
  }
  .topbar-left { flex: 1; min-width: 0; gap: 8px; }
  .topbar-right { gap: 6px; flex-shrink: 0; }
  .page-title { font-size: 15.5px; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
  [data-theme="light"] .topbar {
    box-shadow: 0 10px 26px rgba(15, 23, 42, 0.10), inset 0 1px 0 rgba(255, 255, 255, 0.85);
  }
  .topbar-center, .search-box, #modeTopPill { display: none; }
  .content { padding: 16px 14px 104px; }
  .dash-mid-split, .grid-2, .match-grid { grid-template-columns: 1fr; }
}
@media (max-width: 520px) {
  .lang-switch, .lang-toggle, #notifBtn { display: none !important; }
  .topbar .btn { padding: 7px 12px; font-size: 12.5px; }
  .grid-4 { grid-template-columns: 1fr; }
}

.mode-switcher {
  display: grid; grid-template-columns: repeat(3, 1fr); gap: 3px;
  background: rgba(0, 0, 0, 0.22); border: 1px solid var(--border-subtle);
  border-radius: 11px; padding: 3px; margin-bottom: 12px;
}
.mode-btn {
  border: none; background: transparent; color: var(--text-muted);
  font-size: 11px; font-weight: 600; padding: 6px 4px; border-radius: 8px; cursor: pointer;
}
.mode-btn.active { background: var(--lavender); color: #FFFFFF; }
.q-editor-card { background: rgba(0,0,0,0.18); border: 1px solid var(--border-subtle); border-radius: 12px; padding: 14px; margin-top: 10px; }

@media (prefers-reduced-motion: reduce) {
  *, *::before, *::after { animation-duration: 0.01ms !important; transition-duration: 0.01ms !important; }
}
`;
