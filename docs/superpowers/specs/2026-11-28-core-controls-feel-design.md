# Core controls that feel alive: Design

Date: 2026-11-28
Status: Approved by the owner 2026-11-28. Nothing here is built.
Part of: the Flutter app. Follows the owner's design inspiration for all apps
(`~/.claude/design/inspiration-living-ui.md`).

## Intent

The owner is tired of boring UI: using a control should make the person feel
something. This first step covers the controls buyers and sellers touch most.

## Goals, non-goals, anti-goals

**Goals:** elastic press feedback, controls that change into their next state,
and a safer, livelier way to remove things. Smooth on mid-range Android.

**Non-goals:** new switches or sliders (no screen has one), the upload card,
panels and tooltips from the reference video, new colours, the dashboard.

**Anti-goals:** an animation that delays a tap or a screen change; motion as the
only sign of what happened; payment screens that feel playful before the facts
are clear.

## Approaches

| | What | Trade-off |
|---|---|---|
| A. **Chosen** | Our own shared widgets on Flutter's built-in animation and springs | No new dependency, full control; each motion is tuned by hand |
| B | An animation package | Quicker fades and sequences; little help with elastic shapes |
| C | Designer-made Rive or Lottie files | Richest; needs a designer, adds size, harder to theme |

The owner picked A on 2026-11-28.

## The controls

All live in `app/lib/core/ui/`. Colours and spacing stay "Abuja Dusk"
(`context.tokens`). Durations below are starting values, tuned on the phone.

1. **Press.** `Pressable` and the filled and outlined buttons squash on press-in
   (about 0.96) and spring back with a small overshoot. The press-in starts on
   touch; the action is not delayed.
2. **Main button.** `LoadingButton`: label to spinner and back with an upward
   cross-fade. A new "done" state draws a tick and pulses one soft halo, then
   returns to the label after about 1.2 s. It is used only where the screen
   stays put, which today means "Add to cart" (the flying bag stays). Screens
   that move on after success do so at once, with no tick.
3. **Quantity stepper.** The number rolls up or down when the server confirms.
   The small spinner while waiting stays.
4. **Cart badge.** The bag wobbles and the badge pulses when the count changes,
   not on first load.
5. **Hold to remove.** A red fill sweeps across while held (about 800 ms) and
   springs back if released early. A short tap says "Hold to remove". It replaces
   the confirmation popups:
   - Cart line at quantity 1: minus becomes a bin that must be held. After
     removal a message offers **Undo**, which sets the old quantity again. If
     that fails, the usual "could not update" message shows.
   - Cart line no longer available: hold to remove, no Undo (it cannot be
     added again).
   - Saved address: hold to delete, no Undo. The deletion stays as final as it
     is today; no extra copy of the address is kept.

## The other controls

Added 2026-11-28 at the owner's request ("use it for other controls too"). This
widens the first step to every control the app has today. The rules below apply
to these too.

6. **Text buttons, icon buttons and account rows** squash on press like the rest.
7. **Choice chips** (product options, categories) squash on press, and the chosen
   one pops once as its fill arrives.
8. **Tabs.** The bottom bar's chosen icon bounces once. The list view's tab line
   stretches as it travels.
9. **Text fields and code boxes.** A new error shakes the field once. Each code
   digit pops into its box.
10. **Popups** spring in. Messages at the bottom keep the platform motion.

Not covered: the market map and room gestures, which have their own camera, and
controls the app does not have yet (switches, sliders).

## Rules for every control

- Reduced motion: no squash, wobble, roll or halo; a short fade or an instant
  change. The hold fill stays, because it shows progress.
- Screen readers and switch access cannot be asked to hold: activating a hold
  control opens the existing confirmation popup instead.
- Haptics: light on primary actions, a selection tick on the stepper, a medium
  one when a hold completes.
- Text labels always say what happened.
- Tap targets stay at least 48 dp.

## Testing

Widget tests for each control, including early release, reduced motion, the
screen-reader path and a failed Undo. Update the cart and address tests that
tap the old popups. Run the whole app suite, then try it on the Redmi for feel
and dropped frames.

## Left to the builder

Spring constants, exact durations and how the press effect wraps the stock
buttons.
