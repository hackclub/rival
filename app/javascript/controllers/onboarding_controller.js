import { Controller } from "@hotwired/stimulus"

// Mr. P's tour (shared/_onboarding). It spans pages and a trip to Hackatime,
// so where someone is in it is kept in localStorage; the server only knows
// whether it's finished. Each page picks up from the saved stage:
//
//   intro → create → form → created → shop → shop-intro → done
//
// The speech box sits at the bottom of the page. While a project popup (a
// modal <dialog>) is open it's moved inside it, since everything outside a
// modal dialog can't be clicked.
const TYPE_MS = 26
const reducedMotion = () => window.matchMedia("(prefers-reduced-motion: reduce)").matches

class Cancelled extends Error {}

export default class extends Controller {
  static values = { user: Number, page: String, hasProjects: Boolean, url: String }

  connect() {
    this.key = `rival:onboarding:${this.userValue}`
    // The server says it isn't finished, so a "done" kept here is stale (the tour was reset).
    if (this.stage === "done") this.stage = "intro"

    this.box = this.element.querySelector(".guide__box")
    this.scrim = this.element.querySelector(".guide__scrim")
    this.text = this.box.querySelector(".guide__text")
    this.choices = this.box.querySelector(".guide__choices")
    this.hint = this.box.querySelector(".guide__hint")
    this.next = this.box.querySelector(".guide__next")
    this.cleanups = []

    this.listen(this.next, "click", () => this.advance())
    this.listen(this.box.querySelector(".guide__skip"), "click", () => this.finish())
    this.resizeObserver = new ResizeObserver(() => {
      document.documentElement.style.setProperty("--guide-h", `${this.box.offsetHeight}px`)
    })
    this.resizeObserver.observe(this.box)

    // Wherever a popup opens or closes, Mr. P moves to be on top of it.
    this.dialogObserver = new MutationObserver(() => this.mount())
    this.dialogObserver.observe(document.body, { subtree: true, attributes: true, attributeFilter: ["open"], childList: true })

    this.mount()
    this.element.hidden = false
    this.run(() => this.resume())
  }

  disconnect() {
    this.cancel()
    this.cleanups?.forEach((cleanup) => cleanup())
    this.resizeObserver?.disconnect()
    this.dialogObserver?.disconnect()
    this.unspot()
    this.box?.closest("dialog")?.classList.remove("modal--guided")
    if (this.box && this.box.parentElement !== this.element) this.box.remove()
  }

  // Stages ------------------------------------------------------------------

  async resume() {
    const stage = this.stage

    if (this.pageValue === "projects") {
      if (stage === "intro") return this.intro()
      if (stage === "created") return this.hasProjectsValue ? this.created() : this.resumeForm()
      if (stage === "form") return this.resumeForm()
      if (stage === "create") return this.createProject()
      return this.goToShop()
    }
    if (this.pageValue === "shop" && (stage === "shop" || stage === "shop-intro")) return this.shop()
    if (stage === "shop" || stage === "shop-intro") return this.goToShop()
    return this.goToProjects()
  }

  async intro() {
    this.stage = "intro"
    this.showScrim(true)
    await this.say("hello")
    await this.say("deal")
    const answer = await this.say("bots")
    await this.say(`bots-${answer}`)

    if (this.hasProjectsValue) {
      await this.say("has-projects")
      return this.goToShop()
    }
    return this.createProject()
  }

  async createProject() {
    this.stage = "create"
    this.showScrim(false)
    const card = document.querySelector('.project-grid [data-onboarding="new-project"]')
    this.spot(card)
    this.show("create")
    await this.clickOn('[data-onboarding="new-project"]')
    return this.form(0)
  }

  // Back from a failed create, the popup is open with errors: start at the
  // first one. Otherwise wait for them to open it again.
  async resumeForm() {
    const dialog = this.newProjectDialog
    if (!dialog?.open) return this.createProject()
    const steps = this.formSteps(dialog)
    const firstInvalid = steps.findIndex((step) => step.el?.closest(".field--invalid") || step.el?.matches?.("[aria-invalid=true]"))
    return this.form(Math.max(firstInvalid, 0))
  }

  async form(start) {
    this.stage = "form"
    const dialog = this.newProjectDialog
    await nextFrame()
    if (!dialog?.open) return this.createProject()

    // Closing the popup goes back a step; creating moves on (the page goes too).
    this.listen(dialog, "close", () => this.run(() => this.createProject()), { once: true })
    this.listen(dialog.querySelector("form"), "submit", () => { this.stage = "created" }, { once: true })

    const steps = this.formSteps(dialog)
    for (const step of steps.slice(start)) {
      if (!step.el) continue
      this.spot(step.el.closest(".field") || step.el)
      if (step.focus) step.el.focus({ preventScroll: true })
      await this.say(step.line, { gate: step.gate ? step.el : null, waitOnly: step.last })
    }
  }

  formSteps(dialog) {
    const field = (name) => dialog.querySelector(`[name="project[${name}]"]`)
    return [
      { line: "form-name", el: field("name"), gate: true, focus: true },
      { line: "form-description", el: field("description"), gate: true, focus: true },
      { line: "form-repo", el: field("repo_url"), focus: true },
      { line: "form-demo", el: field("demo_url"), focus: true },
      { line: "form-cover", el: dialog.querySelector('[data-onboarding="cover"]') },
      { line: "form-hackatime", el: dialog.querySelector('[data-onboarding="hackatime"]') },
      { line: "form-create", el: dialog.querySelector('[data-onboarding="create"]'), last: true }
    ]
  }

  // Their new project's popup is open (it reopens after creating, and after
  // the trip to Hackatime).
  async created() {
    await nextFrame()
    const dialog = document.querySelector(".project-grid dialog[open]")
    if (dialog) {
      await this.say("created", { fill: { project: dialog.querySelector(".modal__title")?.textContent.trim() } })
      dialog.close()
    }
    return this.goToShop()
  }

  async goToShop() {
    this.stage = "shop"
    this.showScrim(false)
    this.spot(document.querySelector('.side-nav [data-onboarding="shop"]'))
    this.show("go-shop")
    await this.clickOn('.side-nav [data-onboarding="shop"]')
    this.stage = "shop-intro"
  }

  async goToProjects() {
    this.showScrim(false)
    this.spot(document.querySelector('.side-nav [data-onboarding="projects"]'))
    this.show("go-projects")
  }

  async shop() {
    this.stage = "shop-intro"
    this.showScrim(true)
    await this.say("shop")
    await this.say("done")
    this.finish()
  }

  // Tells the server it's done (it's never shown again), then leaves.
  async finish() {
    this.stage = "done"
    this.cancel()
    this.unspot()
    this.element.classList.add("guide--leaving")
    try {
      const response = await fetch(this.urlValue, {
        method: "PATCH",
        headers: { "X-CSRF-Token": document.querySelector("meta[name=csrf-token]")?.content, Accept: "text/plain" },
        credentials: "same-origin",
        keepalive: true // still sent if they click away right now
      })
      // "done" stays saved either way, so a page Turbo restores from its
      // cache doesn't start the tour again.
      if (!response.ok) console.warn("Couldn't save that the tour is done", response.status)
    } catch {
      // Offline: it's still "done" here, and the next page tells the server.
    }
    this.box?.closest("dialog")?.classList.remove("modal--guided")
    this.box?.remove()
    this.element.remove()
  }

  // Speaking ----------------------------------------------------------------

  // Shows one line, typed out. Resolves when they press next (or pick a
  // choice, with its index). With `gate`, next waits for that field to be
  // filled in. Lines with a data-hint wait for something else instead, and
  // resolve once typed.
  async say(name, { fill = {}, gate = null, waitOnly = false } = {}) {
    this.cancel()
    const template = this.element.querySelector(`template[data-line="${name}"]`)
    const content = template.content.cloneNode(true)
    for (const [slot, value] of Object.entries(fill)) {
      if (value) content.querySelectorAll(`[data-slot="${slot}"]`).forEach((node) => { node.textContent = value })
    }

    const choices = template.dataset.choices?.split("|") || []
    const waits = template.dataset.hint && !gate
    this.choices.replaceChildren()
    this.choices.hidden = true
    this.hint.hidden = !template.dataset.hint
    this.hint.textContent = template.dataset.hint || ""
    this.next.hidden = waits || waitOnly || choices.length > 0
    this.next.textContent = `...${template.dataset.next || "next"}`
    this.next.disabled = false

    const token = (this.token = {})
    await this.type(content, token)
    if (this.token !== token) throw new Cancelled()

    if (choices.length) {
      this.choices.hidden = false
      choices.forEach((label, index) => {
        const button = document.createElement("button")
        button.type = "button"
        button.className = "guide__choice"
        button.textContent = label
        button.addEventListener("click", () => this.resolveNext?.(index))
        this.choices.append(button)
      })
      this.choices.querySelector("button").focus({ preventScroll: true })
    } else if (gate) {
      const update = () => {
        const filled = gate.value.trim() !== ""
        this.next.disabled = !filled
        this.hint.hidden = filled
      }
      update()
      this.listenOnce(gate, "input", update)
    } else if (!this.next.hidden && this.scrim && !this.scrim.hidden) {
      this.next.focus({ preventScroll: true })
    }
    if (waits || waitOnly) return

    return new Promise((resolve, reject) => {
      this.resolveNext = (value) => { this.resolveNext = this.rejectNext = null; resolve(value) }
      this.rejectNext = () => reject(new Cancelled())
    })
  }

  // A line that waits on something else (a click), not on next.
  show(name) {
    this.say(name).catch((error) => { if (!(error instanceof Cancelled)) throw error })
  }

  // Types the line out a few letters at a time (all at once when motion is
  // reduced). Pressing next while it types shows the rest.
  async type(content, token) {
    this.text.replaceChildren(content)
    if (reducedMotion()) return

    const walker = document.createTreeWalker(this.text, NodeFilter.SHOW_TEXT)
    const nodes = []
    while (walker.nextNode()) nodes.push([ walker.currentNode, walker.currentNode.textContent ])
    nodes.forEach(([ node ]) => { node.textContent = "" })

    this.element.classList.add("guide--talking")
    this.typing = true
    for (const [ node, full ] of nodes) {
      for (let i = 1; i <= full.length && this.typing; i += 2) {
        node.textContent = full.slice(0, i)
        await sleep(TYPE_MS)
        if (this.token !== token) return
      }
      node.textContent = full
    }
    this.typing = false
    this.element.classList.remove("guide--talking")
  }

  advance() {
    if (this.typing) this.typing = false
    else this.resolveNext?.()
  }

  // Helpers -----------------------------------------------------------------

  // Runs a stage, ignoring the Cancelled a newer stage leaves behind.
  run(stage) {
    stage().catch((error) => { if (!(error instanceof Cancelled)) throw error })
  }

  cancel() {
    this.typing = false
    this.token = null
    this.rejectNext?.()
    this.resolveNext = this.rejectNext = null
    this.gateCleanup?.()
  }

  // Resolves on the next click on anything matching `selector`. Listens
  // before the click reaches the page, which may navigate on it.
  clickOn(selector) {
    return new Promise((resolve) => {
      const onClick = (event) => {
        if (!event.target.closest?.(selector)) return
        document.removeEventListener("click", onClick, true)
        resolve()
      }
      this.listen(document, "click", onClick, { capture: true })
    })
  }

  // Puts the box inside the innermost open popup, or back in its own place
  // when none is open. Nested popups come later in the page, so the last open
  // dialog is the one on top.
  mount() {
    const dialogs = document.querySelectorAll("dialog[open]")
    const top = dialogs[dialogs.length - 1]
    const current = this.box.closest("dialog")
    if (current === (top ?? null) && (top || this.box.parentElement === this.element)) return

    current?.classList.remove("modal--guided")
    if (top) {
      top.classList.add("modal--guided")
      top.append(this.box)
    } else {
      this.element.append(this.box)
    }
  }

  spot(element) {
    this.unspot()
    if (!element) return
    element.classList.add("guide-spot")
    this.spotted = element

    // Bring it into view if it's off screen or behind the speech box.
    const rect = element.getBoundingClientRect()
    const visibleBottom = this.box.getBoundingClientRect().top - 80 // his head pokes up above the box
    if (rect.top < 0 || rect.bottom > visibleBottom) {
      element.scrollIntoView({ block: "center", behavior: reducedMotion() ? "auto" : "smooth" })
    }
  }

  unspot() {
    this.spotted?.classList.remove("guide-spot")
    this.spotted = null
  }

  showScrim(on) {
    this.scrim.hidden = !on
  }

  listen(target, type, handler, options) {
    target.addEventListener(type, handler, options)
    this.cleanups.push(() => target.removeEventListener(type, handler, options))
  }

  listenOnce(target, type, handler) {
    this.gateCleanup?.()
    target.addEventListener(type, handler)
    this.gateCleanup = () => { target.removeEventListener(type, handler); this.gateCleanup = null }
  }

  get newProjectDialog() {
    return document.querySelector('dialog[aria-labelledby="new_project_title"]')
  }

  get stage() {
    try { return localStorage.getItem(this.key) || "intro" } catch { return this.memoryStage || "intro" }
  }

  set stage(value) {
    this.memoryStage = value
    try { localStorage.setItem(this.key, value) } catch { /* private browsing: kept for this page only */ }
  }
}

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms))
const nextFrame = () => new Promise((resolve) => requestAnimationFrame(() => resolve()))
