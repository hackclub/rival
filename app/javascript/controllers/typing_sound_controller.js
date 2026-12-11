import { Controller } from "@hotwired/stimulus"
import * as sound from "lib/sound"

// Keyboard sounds while typing in any text field of the signed-in area (on
// layouts/dashboard's <body>), like a soft mechanical keyboard: a clicky tick
// for letters, each a touch different so a word sounds like typing and not a
// metronome; a deeper thunk for space; a little downward blip for backspace;
// and a two-note ding for enter. Uses lib/sound, so the side nav's Sound
// switch mutes it.
const TEXT_TYPES = new Set([ "text", "search", "email", "url", "tel", "password", "number", "" ])
const HELD_GAP_MS = 45 // a held key repeats fast: only every so often makes a sound

export default class extends Controller {
  connect() {
    this.lastHeld = 0
    this.onKeyDown = this.key.bind(this)
    this.element.addEventListener("keydown", this.onKeyDown)
  }

  disconnect() {
    this.element.removeEventListener("keydown", this.onKeyDown)
  }

  key(event) {
    if (event.metaKey || event.ctrlKey || event.altKey || event.isComposing) return
    if (!this.isTextField(event.target)) return
    if (event.repeat) {
      if (event.timeStamp - this.lastHeld < HELD_GAP_MS) return
      this.lastHeld = event.timeStamp
    }

    const ctx = sound.ready()
    if (!ctx) return

    if (event.key === " ") this.space(ctx)
    else if (event.key === "Backspace" || event.key === "Delete") this.erase(ctx)
    else if (event.key === "Enter") this.enter(ctx, event.target)
    else if (event.key.length === 1) this.letter(ctx)
  }

  isTextField(el) {
    if (el.isContentEditable) return true
    if (el.tagName === "TEXTAREA") return !el.readOnly && !el.disabled
    if (el.tagName === "INPUT") return TEXT_TYPES.has(el.type) && !el.readOnly && !el.disabled
    return false
  }

  // The switch's click, then the keycap landing, pitched a little at random.
  letter(ctx) {
    const wobble = 1 + (Math.random() - 0.5) * 0.18
    sound.noise(ctx, { length: 0.012, peak: 0.07, filter: "bandpass", frequency: 4200 * wobble })
    sound.tone(ctx, { type: "triangle", from: 520 * wobble, to: 300 * wobble, peak: 0.05, length: 0.045 })
  }

  // The long space bar: lower, rounder, with a rattle.
  space(ctx) {
    sound.noise(ctx, { length: 0.03, peak: 0.06, filter: "lowpass", frequency: 1400 })
    sound.tone(ctx, { from: 210, to: 130, peak: 0.11, length: 0.07 })
  }

  // Backspace: a quick blip that falls, like taking it back.
  erase(ctx) {
    sound.noise(ctx, { length: 0.01, peak: 0.05, filter: "bandpass", frequency: 3000 })
    sound.tone(ctx, { type: "square", from: 660, to: 330, peak: 0.03, length: 0.06 })
  }

  // Enter: a little ding going up (a new line in a textarea gets a softer one).
  enter(ctx, field) {
    const soft = field.tagName === "TEXTAREA"
    sound.noise(ctx, { length: 0.015, peak: 0.06, filter: "bandpass", frequency: 3600 })
    sound.tone(ctx, { type: "triangle", from: 880, peak: soft ? 0.04 : 0.07, length: 0.14 })
    sound.tone(ctx, { type: "triangle", from: 1320, at: 0.06, peak: soft ? 0.03 : 0.06, length: 0.22 })
  }
}
