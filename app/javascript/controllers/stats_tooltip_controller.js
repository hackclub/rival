import { Controller } from "@hotwired/stimulus"

// The stats page's chart tooltips: pointing at anything with data-tooltip
// shows its text just above it. Every value is on the page without it too
// (labels and tables); this is for reading a column at a glance.
export default class extends Controller {
  static targets = ["tip"]

  show({ target }) {
    const mark = target.closest?.("[data-tooltip]")
    if (!mark || !this.element.contains(mark)) return

    const tip = this.tipTarget
    tip.textContent = mark.dataset.tooltip
    tip.hidden = false
    const box = this.element.getBoundingClientRect()
    const at = mark.getBoundingClientRect()
    const size = tip.getBoundingClientRect()
    const left = Math.min(Math.max(at.left + at.width / 2 - size.width / 2 - box.left, 0), box.width - size.width)
    tip.style.left = `${left}px`
    tip.style.top = `${at.top - box.top - size.height - 8}px`
  }

  hide({ target, relatedTarget }) {
    const mark = target.closest?.("[data-tooltip]")
    if (mark && !mark.contains(relatedTarget)) this.tipTarget.hidden = true
  }
}
