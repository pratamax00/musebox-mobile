# MuseBox Mobile — Design System

This document defines the visual language, color tokens, interaction rules, and icon geometry for **MuseBox Mobile**.

---

## 1. Visual Philosophy

- **OLED-First Monochrome**: True black `#000000` canvas eliminates OLED pixel glow and maximizes battery life.
- **High-Contrast Hierarchy**: Stark White (`#FFFFFF`) is reserved strictly for primary CTAs, active chips, unread badges, and owner message bubbles.
- **Micro Semantic Color**: Color is used sparingly only to signal live state or urgency — never as decorative noise.
- **Zero Emoji UI**: All UI icons are crisp Material vectors or custom geometric `CustomPainter` paths.

---

## 2. Color Tokens (OLED Dark Default)

| Token | Hex | Usage |
| :--- | :--- | :--- |
| `canvas.oled` | `#000000` | Root scaffold, chat canvas, Android system bars |
| `surface.bar` | `#0A0A0A` | Top AppBar, Docked Bottom Nav, Composer bar, Inputs |
| `surface.card` | `#141414` | Room cards, Account cards, Agent bubbles, Settings groups |
| `surface.elevated` | `#1F1F1F` | Active nav pill, tag chips, selected cards |
| `border.hairline` | `#222222` / `#262626` | 1px card & input strokes, list dividers |
| `accent.stark` | `#FFFFFF` | Primary CTA fill, active chip fill, human bubble, Send button |
| `text.primary` | `#FFFFFF` | Titles, agent names, primary values |
| `text.secondary` | `#8E8E93` | Subtitles, metadata, timestamps |
| `text.section` | `#737373` | Uppercase tracked section labels (`10.5px`–`11px`) |
| `semantic.live` | `#22C55E` | Online WS dot, active room border (`#1F3D2B`), Drive synced |
| `semantic.warn` | `#F59E0B` | `Ketua` badge, low quota (`<30%`), reconnecting banner |
| `semantic.danger` | `#EF4444` | Emergency `Stop` pill, destructive delete/logout |

---

## 3. Logo Specification

- **Form**: Solid geometric folded 3D **`M` ribbon** centered inside an obsidian squircle (`#0D0D0D`, `1px` `#2A2A2A` border).
- **Planes**:
  - Outer left & right isometric pillars: `#FFFFFF`
  - Inner left folded diagonal (shadow facet): `#A3A3A3`
  - Inner right folded diagonal (lit facet): `#E5E5E5`
- **Export Discipline**: Android launcher icons (`mdpi` through `xxxhdpi`) are rendered at **4x supersampling** and downscaled with `LANCZOS` resampling in CI.

---

## 4. Motion, 120Hz & Android Gestures

- **Refresh Rate**: `MainActivity.kt` locks `preferredDisplayModeId` to the highest refresh rate supported at native physical resolution (`120Hz`/`144Hz`).
- **Scroll Physics**: `BouncingScrollPhysics` with `RepaintBoundary` per list item.
- **Navigation**:
  - 4-tab bottom bar (`Chat`, `Akun`, `Vault`, `Setelan`) with `54×30` rounded pill indicator.
  - Hold-to-select enters Contextual Action Bar (`N dipilih`) with medium haptic feedback.
  - Swipe right on room card = Pin/Unpin; swipe left = Mark Read.
  - System Back (`PopScope`): dismisses selection → returns to `Chat` → double-back exit.
