import { Controller } from "@hotwired/stimulus"

// Measure the stationary sheet underneath, so tilting never shifts the origin.
export default class extends Controller {
  connect() {
    this.enabled = matchMedia("(hover: hover) and (prefers-reduced-motion: no-preference)")
  }

  move(event) {
    if (!this.enabled.matches || event.pointerType === "touch") return
    const { left, top, width, height } = this.element.getBoundingClientRect()
    const x = (event.clientX - left) / width - 0.5
    const y = (event.clientY - top) / height - 0.5
    this.element.style.setProperty("--pitch", `${-y * 13}deg`)
    this.element.style.setProperty("--yaw", `${x * 15}deg`)
  }

  reset() {
    this.element.style.removeProperty("--pitch")
    this.element.style.removeProperty("--yaw")
  }

  disconnect() {
    this.reset()
  }
}
