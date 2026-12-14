import { Controller } from "@hotwired/stimulus"

// A stack of cards switched with folder tabs (WAI-ARIA tabs pattern,
// automatic activation).
//
// Moving forward deals the top card off to the left while the next one rises
// out of the stack; moving back slides the previous card in on top while the
// current one sinks into the stack.
const DURATION = 460
const EASING = "cubic-bezier(0.22, 1, 0.36, 1)"

const AT_REST = { transform: "perspective(1100px) translate3d(0, 0, 0) rotateY(0deg) rotateZ(0deg)", opacity: 1 }
const LIFTED = { transform: "perspective(1100px) translate3d(-9%, -3%, 38px) rotateY(-13deg) rotateZ(-3deg)", opacity: 1 }
const IN_STACK = { transform: "perspective(1100px) translate3d(14px, 14px, -45px) rotateX(4deg)", opacity: 0 }
const DEALT_OFF = { transform: "perspective(1100px) translate3d(-42%, -4%, 60px) rotateY(-24deg) rotateZ(-7deg)", opacity: 0 }

export default class extends Controller {
  static targets = ["tab", "panel"]

  connect() {
    this.motion = window.matchMedia("(prefers-reduced-motion: reduce)")
    this.animations = []
    this.index = Math.max(0, this.tabTargets.findIndex((tab) => tab.getAttribute("aria-selected") === "true"))
  }

  disconnect() {
    // Leave a clean DOM behind for Turbo's page cache.
    this.settle()
  }

  select(event) {
    this.show(this.tabTargets.indexOf(event.currentTarget))
  }

  navigate(event) {
    const current = this.tabTargets.indexOf(event.currentTarget)
    const last = this.tabTargets.length - 1
    let next

    switch (event.key) {
      case "ArrowRight": next = current === last ? 0 : current + 1; break
      case "ArrowLeft": next = current === 0 ? last : current - 1; break
      case "Home": next = 0; break
      case "End": next = last; break
      default: return
    }

    event.preventDefault()
    this.show(next)
    this.tabTargets[next].focus()
  }

  show(index) {
    if (index === this.index || !this.panelTargets[index]) return

    const forward = index > this.index
    const outgoing = this.panelTargets[this.index]
    const incoming = this.panelTargets[index]

    this.settle()
    this.index = index
    this.updateTabs()
    incoming.hidden = false

    if (this.motion.matches || typeof incoming.animate !== "function") {
      outgoing.hidden = true
      return
    }

    // The card that moves across the front is drawn on top.
    outgoing.style.zIndex = forward ? 2 : 1
    incoming.style.zIndex = forward ? 1 : 2

    const options = { duration: DURATION, easing: EASING, fill: "forwards" }
    this.animations = [
      outgoing.animate(forward ? [AT_REST, LIFTED, DEALT_OFF] : [AT_REST, IN_STACK], options),
      incoming.animate(forward ? [IN_STACK, AT_REST] : [DEALT_OFF, LIFTED, AT_REST], options)
    ]

    const running = this.animations
    Promise.all(running.map((animation) => animation.finished))
      .then(() => { if (this.animations === running) this.settle() })
      .catch(() => {}) // Cancelled by a newer selection, which already settled.
  }

  // Ends any running transition and snaps every panel to its final state.
  settle() {
    this.panelTargets.forEach((panel, i) => {
      panel.hidden = i !== this.index
      panel.style.zIndex = ""
    })
    this.animations.forEach((animation) => animation.cancel())
    this.animations = []
    // Lets card content react to being shown or hidden (e.g. pause a game).
    this.dispatch("change", { detail: { index: this.index } })
  }

  updateTabs() {
    this.tabTargets.forEach((tab, i) => {
      const selected = i === this.index
      tab.setAttribute("aria-selected", selected)
      tab.tabIndex = selected ? 0 : -1
    })
    this.revealSelectedTab()
  }

  // On very narrow screens the tab strip scrolls; keep the selected tab in view
  // without scrolling the page itself.
  revealSelectedTab() {
    const tab = this.tabTargets[this.index]
    const strip = tab.parentElement
    if (strip.scrollWidth <= strip.clientWidth) return

    const tabBox = tab.getBoundingClientRect()
    const stripBox = strip.getBoundingClientRect()
    if (tabBox.left < stripBox.left) {
      strip.scrollLeft += tabBox.left - stripBox.left
    } else if (tabBox.right > stripBox.right) {
      strip.scrollLeft += tabBox.right - stripBox.right
    }
  }
}
