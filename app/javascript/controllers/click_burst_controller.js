import { Controller } from "@hotwired/stimulus"
import * as sound from "lib/sound"

// A little doodle burst wherever you click in the signed-in area (on
// layouts/dashboard's <body>): ink strokes flick out from the pointer, like
// Mr. P's excitement marks, and now and then a red X, O or + pops up and
// floats away. Drawn in CSS (click_burst.css) and moved with the Web
// Animations API; not drawn when motion is reduced.
//
// Each click also makes a sound (lib/sound, muted from the side nav): a
// pencil tick and a plucked note from a pentatonic scale, so quick clicks
// play a little tune; a deeper "thock" on buttons and links; and a sparkly
// run up when a glyph pops out.
const RAYS = 7
const NOTES = [ 784, 880, 1047, 1175, 1319, 1568 ] // G5 A5 C6 D6 E6 G6
const PRESSABLE = "a[href], button, input, select, textarea, label, summary, [role=button]"
const GLYPHS = {
  x: '<path d="M3 3l10 10M13 3L3 13"/>',
  o: '<circle cx="8" cy="8" r="5.5"/>',
  plus: '<path d="M8 2v12M2 8h12"/>'
}

export default class extends Controller {
  connect() {
    this.motion = window.matchMedia("(prefers-reduced-motion: reduce)")
    this.onPointerDown = this.burst.bind(this)
    this.element.addEventListener("pointerdown", this.onPointerDown)
  }

  disconnect() {
    this.element.removeEventListener("pointerdown", this.onPointerDown)
  }

  burst(event) {
    if (event.button !== 0 || !event.isPrimary) return

    // A glyph on about one click in three, so it stays a surprise.
    const withGlyph = Math.random() < 0.35
    this.play({ pressable: !!event.target.closest?.(PRESSABLE), sparkle: withGlyph && !this.motion.matches })
    if (this.motion.matches) return

    const burst = document.createElement("div")
    burst.className = "click-burst"
    burst.setAttribute("aria-hidden", "true")
    burst.style.left = `${event.clientX}px`
    burst.style.top = `${event.clientY}px`

    // Spread evenly, then turned a random amount so no two look the same.
    const turn = Math.random() * 360
    const animations = []
    for (let i = 0; i < RAYS; i++) {
      const ray = document.createElement("span")
      ray.className = "click-burst__ray"
      const angle = turn + (360 / RAYS) * i + (Math.random() - 0.5) * 18
      const from = 8 + Math.random() * 3
      const to = 22 + Math.random() * 10
      burst.append(ray)
      animations.push(ray.animate([
        { transform: `rotate(${angle}deg) translateY(-${from}px) scaleY(1)`, opacity: 1 },
        { transform: `rotate(${angle}deg) translateY(-${to}px) scaleY(0.2)`, opacity: 0 }
      ], { duration: 420, easing: "cubic-bezier(0.2, 0.8, 0.3, 1)", fill: "forwards" }))
    }

    if (withGlyph) {
      const names = Object.keys(GLYPHS)
      const glyph = document.createElementNS("http://www.w3.org/2000/svg", "svg")
      glyph.setAttribute("viewBox", "0 0 16 16")
      glyph.classList.add("click-burst__glyph")
      glyph.innerHTML = GLYPHS[names[Math.floor(Math.random() * names.length)]]
      burst.append(glyph)
      const drift = (Math.random() - 0.5) * 30
      const spin = (Math.random() - 0.5) * 60
      animations.push(glyph.animate([
        { transform: "translate(-50%, -50%) scale(0.3) rotate(0deg)", opacity: 0 },
        { transform: `translate(calc(-50% + ${drift * 0.4}px), -170%) scale(1.15) rotate(${spin * 0.5}deg)`, opacity: 1, offset: 0.3 },
        { transform: `translate(calc(-50% + ${drift}px), -320%) scale(0.9) rotate(${spin}deg)`, opacity: 0 }
      ], { duration: 700, easing: "ease-out", fill: "forwards" }))
    }

    // An open modal sits in the top layer, over anything in the page, so a
    // click inside one bursts inside it.
    const host = event.target.closest?.("dialog[open]") || document.body
    host.append(burst)
    Promise.all(animations.map((animation) => animation.finished))
      .catch(() => {})
      .finally(() => burst.remove())
  }

  play({ pressable, sparkle }) {
    const ctx = sound.ready()
    if (!ctx) return

    // The pencil touching paper.
    sound.noise(ctx, { length: 0.018, peak: 0.05, frequency: 3200 })

    const note = NOTES[Math.floor(Math.random() * NOTES.length)]
    if (pressable) {
      // Buttons and links: a rounder, lower thock under the note.
      sound.tone(ctx, { from: 190, to: 95, peak: 0.16, length: 0.09 })
      sound.tone(ctx, { type: "triangle", from: note / 2, to: note / 2 * 0.97, peak: 0.06, length: 0.12 })
    } else {
      sound.tone(ctx, { type: "triangle", from: note, to: note * 0.97, peak: 0.05, length: 0.1 })
    }

    // The glyph: a quick sparkle up from the note.
    if (sparkle) {
      [ 1.25, 1.5, 2 ].forEach((ratio, i) => {
        sound.tone(ctx, { from: note * ratio, at: 0.05 + i * 0.045, peak: 0.035, length: 0.12 })
      })
    }
  }
}
