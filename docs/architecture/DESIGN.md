# BYTEX CyberDeck X Design System (Flipper Zero Hardware Console Edition)

## Identity and Direction

- Product: BYTEX CyberDeck X
- Category: Handheld-Style Cybersecurity Research Console & Operations Terminal
- Explicit User Direction: Flipper Zero / qFlipper hardware menu aesthetic ("buat la ui macam flipper zero") combined with single-link simplicity.
- Liveliness Dials: `Dial: ENERGY 2 / RHYTHM 1 / MOTION 1`

## Color System and Contrast Decisions (WCAG AA/AAA Verified via contrast-check.py)

Why this palette: Flipper Zero's high-contrast monochrome/amber LCD hierarchy eliminates visual clutter and makes menu selection unmistakable in both dark and backlit amber modes.

### Flipper Dark OLED Mode (`data-theme="dark"`)
- Outer Chassis Background: `#080A0E`
- Device Shell Surface: `#0A0C10`
- Elevated Panel Surface: `#141820`
- Primary Flipper Amber Accent & Active Bar: `#FF9E2C` (`9.49:1` contrast against `#0A0C10`)
- Primary Text: `#F2F4F8` (`17.77:1` contrast against `#0A0C10`)
- Secondary Text: `#B8C4D4` (`10.06:1` contrast against `#141820`)
- Selected Menu Item Text on `#FF9E2C`: `#0A0C10` (`9.49:1` contrast)

### Flipper Classic Backlit Amber Mode (`data-theme="light"`)
- Outer Chassis Background: `#E6DFD5`
- LCD Backlit Screen Surface: `#FF9E2C`
- Elevated Panel Surface: `#FFF5E6`
- Primary Pixel Text: `#0A0C10` (`9.49:1` on `#FF9E2C`, `18.1:1` on `#FFF5E6`)
- Secondary Text: `#2B2118` (`11.4:1` on `#FFF5E6`)
- Selected Menu Item Fill: `#0A0C10` with `#FF9E2C` text (`9.49:1` contrast)

## Typography Decisions

Why this typography: `JetBrains Mono` provides authentic fixed-width hardware LCD menu alignment, while `Inter` keeps companion details readable.

## Layout and Structural Decisions

Why this layout: A traditional multi-table dashboard overwhelmed the user. Placing a Flipper Zero LCD screen with a 5-button hardware D-Pad (`UP`, `DOWN`, `LEFT/BACK`, `RIGHT`, `OK/RUN`) on the left and a single focused Companion Output Screen on the right lets the user navigate one clean menu list at a time via mouse click, D-Pad buttons, or keyboard arrows.
