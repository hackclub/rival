// Rival's sounds (Mr. P's voice, clicks, typing) are synthesized with Web
// Audio, so there are no sound files. They share one AudioContext and one
// on/off switch, kept in localStorage; every switch on the page (the side
// nav's, Mr. P's) hears about a change through the "rival:sound" event.
//
// Browsers keep audio silent until the first click or key press on the page,
// so the context is unlocked then.
const KEY = "rival:sound:muted"
const EVENT = "rival:sound"

let context
let memoryMuted = false

function audioContext() {
  if (context === undefined) {
    const AudioContext = window.AudioContext || window.webkitAudioContext
    context = AudioContext ? new AudioContext() : null
  }
  return context
}

const unlock = () => { if (audioContext()?.state === "suspended") context.resume() }
document.addEventListener("pointerdown", unlock, true)
document.addEventListener("keydown", unlock, true)

export function isMuted() {
  try { return localStorage.getItem(KEY) === "1" } catch { return memoryMuted }
}

export function setMuted(muted) {
  memoryMuted = muted
  try { localStorage.setItem(KEY, muted ? "1" : "0") } catch { /* kept for this page */ }
  window.dispatchEvent(new CustomEvent(EVENT, { detail: { muted } }))
}

// Calls `callback(muted)` whenever the switch changes; returns a function
// that stops listening.
export function onMutedChange(callback) {
  const handler = (event) => callback(event.detail.muted)
  window.addEventListener(EVENT, handler)
  return () => window.removeEventListener(EVENT, handler)
}

// The running context, or null while muted or still locked.
export function ready() {
  if (isMuted()) return null
  const ctx = audioContext()
  if (ctx?.state === "suspended") ctx.resume() // a click is under way: it may unlock now
  return ctx && ctx.state !== "closed" ? ctx : null
}

// A gain that swells to `peak` and dies away over `length` seconds.
export function envelope(ctx, start, peak, length) {
  const gain = ctx.createGain()
  gain.gain.setValueAtTime(0.0001, start)
  gain.gain.exponentialRampToValueAtTime(peak, start + 0.006)
  gain.gain.exponentialRampToValueAtTime(0.0001, start + length)
  return gain
}

// One oscillator note: `type` wave from `from` Hz (gliding to `to`), shaped
// by envelope().
export function tone(ctx, { type = "sine", from, to = from, at = 0, peak = 0.1, length = 0.1 }) {
  const start = ctx.currentTime + at
  const osc = ctx.createOscillator()
  osc.type = type
  osc.frequency.setValueAtTime(from, start)
  if (to !== from) osc.frequency.exponentialRampToValueAtTime(to, start + length * 0.7)
  osc.connect(envelope(ctx, start, peak, length)).connect(ctx.destination)
  osc.start(start)
  osc.stop(start + length + 0.02)
  return osc
}

// A short burst of filtered noise: a click, a tick, a scratch of pencil.
export function noise(ctx, { at = 0, length = 0.03, peak = 0.08, filter = "highpass", frequency = 2500 }) {
  const start = ctx.currentTime + at
  const buffer = ctx.createBuffer(1, Math.ceil(ctx.sampleRate * length), ctx.sampleRate)
  const data = buffer.getChannelData(0)
  for (let i = 0; i < data.length; i++) data[i] = Math.random() * 2 - 1
  const source = ctx.createBufferSource()
  source.buffer = buffer
  const shape = ctx.createBiquadFilter()
  shape.type = filter
  shape.frequency.value = frequency
  source.connect(shape).connect(envelope(ctx, start, peak, length)).connect(ctx.destination)
  source.start(start)
}
