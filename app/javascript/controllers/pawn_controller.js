import { Controller } from "@hotwired/stimulus"

// Mr. P is a turned chess piece. Each pair is [height on the canvas, radius].
// Draw the foot, stem, collar and head separately for the ink outlines.
const PROFILE = [
  [[107, 32], [103, 37], [94, 37], [89, 33], [86, 26]],
  [[89, 29], [83, 24], [75, 19], [66, 17]],
  [[68, 23], [64, 26], [59, 24], [58, 16]],
  [[61, 15], [56, 23], [47, 28], [35, 29], [25, 24], [18, 15], [15, 6], [15, 0]]
]
const SIDES = 16
const TURN = 2 * Math.PI

export default class extends Controller {
  static targets = ["canvas"]

  connect() {
    this.canvasContext = this.canvasTarget.getContext("2d")
    this.canvasContext.setTransform(3, 0, 0, 3, 0, 0)
    this.motion = matchMedia("(prefers-reduced-motion: reduce)")
    this.yaw = this.goal = 0.35
    this.draw(this.yaw, 0)
    this.canvasTarget.parentElement.disabled = false
  }

  disconnect() {
    cancelAnimationFrame(this.frame)
    this.frame = this.start = null
  }

  look(event) {
    if (event.pointerType === "touch" || this.motion.matches) return
    const box = this.canvasTarget.getBoundingClientRect()
    this.goal = Math.atan2(event.clientX - box.left - box.width / 2, 210) * 0.68
    this.schedule()
  }

  reset() {
    if (this.motion.matches) return
    this.goal = 0.35
    this.schedule()
  }

  spin() {
    if (this.motion.matches) {
      this.yaw = this.goal = -this.yaw
      this.draw(this.yaw, 0)
      return
    }
    this.start ??= performance.now()
    this.schedule()
  }

  schedule() {
    this.frame ??= requestAnimationFrame(time => this.tick(time))
  }

  tick(time) {
    this.frame = null
    this.yaw += (this.goal - this.yaw) * 0.2
    const t = this.start == null ? 1 : Math.max(0, Math.min(1, (time - this.start) / 680))
    const jump = Math.sin(Math.PI * t)
    this.draw(this.yaw + TURN * (1 - (1 - t) ** 2), jump)
    if (t === 1) this.start = null
    if (this.start != null || Math.abs(this.goal - this.yaw) > 0.002) this.schedule()
  }

  draw(yaw, jump) {
    const ctx = this.canvasContext
    ctx.clearRect(0, 0, 110, 124)
    ctx.save()
    ctx.translate(55, 0)
    ctx.fillStyle = "#111"
    ctx.beginPath()
    ctx.ellipse(4, 112, 40 - 13 * jump, 8 - 3 * jump, 0, 0, TURN)
    ctx.fill()
    ctx.translate(0, -12 * jump)
    ctx.lineJoin = "round"

    for (const profile of PROFILE) {
      const faces = []
      for (let i = 0; i < SIDES; i++) {
        const a = yaw + TURN * i / SIDES
        const b = a + TURN / SIDES
        const mid = (a + b) / 2
        const point = ([y, r], angle) => [r * Math.sin(angle), y + 0.18 * r * Math.cos(angle)]
        for (let j = 1; j < profile.length; j++) {
          const lower = profile[j - 1], upper = profile[j]
          const slope = Math.atan2(lower[1] - upper[1], lower[0] - upper[0])
          // Cull the far side and light the facets from the upper left.
          if (Math.cos(mid) * Math.cos(slope) + 0.18 * Math.sin(slope) <= 0) continue
          const light = Math.cos(slope) * Math.cos(mid + 0.92) + Math.sin(slope)
          const shade = Math.round(Math.min(255, 218 + light * 43))
          const points = [point(lower, a), point(lower, b), point(upper, b), point(upper, a)]
          faces.push({ points, color: `rgb(${shade} ${shade} ${shade * 0.96 + 9})` })
        }
      }

      // Stroke behind the whole shape so the shared edges stay seamless.
      for (const outline of [true, false]) {
        ctx.lineWidth = outline ? 6 : 0.75
        for (const { points, color } of faces) {
          ctx.beginPath()
          for (const [x, y] of points) ctx.lineTo(x, y)
          ctx.closePath()
          ctx.strokeStyle = outline ? "#111" : color
          ctx.stroke()
          if (!outline) {
            ctx.fillStyle = color
            ctx.fill()
          }
        }
      }
    }

    for (const angle of [yaw - 0.29, yaw + 0.29]) {
      if (Math.cos(angle) <= 0) continue
      ctx.save()
      ctx.translate(28 * Math.sin(angle), 37 + 5 * Math.cos(angle))
      ctx.scale(Math.cos(angle), 1)
      ctx.fillStyle = "#111"
      ctx.beginPath()
      ctx.roundRect(-4.7, -9, 9.4, 18, 4.7)
      ctx.fill()
      ctx.fillStyle = "#fff"
      ctx.beginPath()
      ctx.roundRect(-2.8, -7, 3.8, 6.4, 2)
      ctx.fill()
      ctx.restore()
    }
    ctx.restore()
  }
}
