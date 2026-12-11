import { Controller } from "@hotwired/stimulus"
import * as sound from "lib/sound"

// Mr. P's tour (shared/_onboarding). It spans pages and a trip to Hackatime,
// so where someone is in it is kept in localStorage; the server only knows
// whether it's finished. Each page picks up from the saved stage:
//
//   intro → create → form → created (the Hackatime popup) → hackatime-linking
//   (the trip there and back) or straight to project → shop → shop-intro →
//   goal → goal-set → standings → standings-intro → streak (back on Projects,
//   day by day through their week) → done
//
// The speech box sits at the bottom of the page. While a project popup (a
// modal <dialog>) is open it's moved inside it, since everything outside a
// modal dialog can't be clicked.
const TYPE_MS = 26
const reducedMotion = () => window.matchMedia("(prefers-reduced-motion: reduce)").matches

class Cancelled extends Error {}

// Mr. P's voice: a little synth babble, one blip per few letters typed, pitched
// by the letter so each line has its own tune. Uses Rival's shared sound
// (lib/sound), so the side nav's switch mutes him too.
const voice = {
  // One syllable for `letter`: vowels sit a bit higher, and every letter has
  // its own note, wobbled a little so it doesn't sound robotic.
  blip(letter) {
    const ctx = sound.ready()
    if (!ctx || !/[a-z0-9]/i.test(letter)) return
    const code = letter.toLowerCase().charCodeAt(0)
    const step = "aeiou".includes(letter.toLowerCase()) ? 7 : code % 5
    const pitch = 330 * 2 ** ((step + (Math.random() - 0.5)) / 12)
    const now = ctx.currentTime

    const osc = ctx.createOscillator()
    osc.type = "square"
    osc.frequency.setValueAtTime(pitch, now)
    osc.frequency.exponentialRampToValueAtTime(pitch * 0.85, now + 0.06)

    const mouth = ctx.createBiquadFilter()
    mouth.type = "bandpass"
    mouth.frequency.value = 900 + (code % 7) * 120
    mouth.Q.value = 1.2

    osc.connect(mouth).connect(sound.envelope(ctx, now, 0.09, 0.07)).connect(ctx.destination)
    osc.start(now)
    osc.stop(now + 0.08)
  },

  // A rising two-note "hm?" when he asks a question.
  ask() {
    const ctx = sound.ready()
    if (!ctx) return
    sound.tone(ctx, { type: "triangle", from: 523, peak: 0.12, length: 0.14 })
    sound.tone(ctx, { type: "triangle", from: 784, at: 0.09, peak: 0.12, length: 0.14 })
  },

  // A little fanfare when the board shows a new piece.
  promote() {
    const ctx = sound.ready()
    if (!ctx) return
    ;[ 523, 659, 784 ].forEach((from, i) => sound.tone(ctx, { type: "triangle", from, at: i * 0.07, peak: 0.1, length: 0.16 }))
  },

  // A soft pop when a new line starts.
  pop() {
    const ctx = sound.ready()
    if (ctx) sound.tone(ctx, { from: 220, to: 660, peak: 0.15, length: 0.09 })
  }
}

export default class extends Controller {
  static values = { user: String, page: String, hasProjects: Boolean, hackatimeLinked: Boolean, url: String }

  connect() {
    // The id and when the account was made, so a reset database (which hands
    // out the same ids again) never picks up an old account's place.
    this.key = `rival:onboarding:${this.userValue}`
    // The server says it isn't finished, so a "done" kept here is stale (the tour was reset).
    if (this.stage === "done") this.stage = "intro"

    this.box = this.element.querySelector(".guide__box")
    this.scrim = this.element.querySelector(".guide__scrim")
    this.text = this.box.querySelector(".guide__text")
    this.choices = this.box.querySelector(".guide__choices")
    this.hint = this.box.querySelector(".guide__hint")
    this.next = this.box.querySelector(".guide__next")
    this.mute = this.box.querySelector(".guide__mute")
    this.cleanups = []

    this.voice = voice
    this.showMuted()
    this.listen(this.mute, "click", () => sound.setMuted(!sound.isMuted()))
    this.cleanups.push(sound.onMutedChange(() => this.showMuted()))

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
      if (stage === "streak") return this.streakTour()
      if (stage === "intro") return this.intro()
      if (stage === "created") return this.hasProjectsValue ? this.created() : this.resumeForm()
      if (stage === "hackatime-linking") return this.project({ returning: true })
      if (stage === "project") return this.project()
      if (stage === "project-saved") return this.project({ saved: true })
      if (stage === "form") return this.resumeForm()
      if (stage === "create") return this.createProject()
      return this.goToShop()
    }
    if (stage === "streak") return this.goToStreak()
    const standingsStages = [ "standings", "standings-intro" ]
    if (this.pageValue === "standings" && standingsStages.includes(stage)) return this.standings()
    if (standingsStages.includes(stage)) return this.goToStandings()
    const shopStages = [ "shop", "shop-intro", "goal", "goal-set" ]
    if (this.pageValue === "shop" && stage === "goal-set") return this.goalSet()
    if (this.pageValue === "shop" && shopStages.includes(stage)) return this.shop()
    if (shopStages.includes(stage)) return this.goToShop()
    return this.goToProjects()
  }

  async intro() {
    this.stage = "intro"
    this.showScrim(true)
    await this.say("hello")
    await this.say("deal")
    const answer = await this.say("bots")
    this.experience = answer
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
    // Never made a bot: point out the starter ideas first.
    const ideas = this.experience === "1" ? [ { line: "form-ideas", el: dialog.querySelector('[data-onboarding="ideas"]') } ] : []
    return [
      ...ideas,
      { line: "form-name", el: field("name"), gate: true, focus: true },
      { line: "form-description", el: field("description"), gate: true, focus: true },
      { line: "form-create", el: dialog.querySelector('[data-onboarding="create"]'), last: true }
    ]
  }

  // Just made. Not linked yet: the Hackatime popup is open, and he explains
  // it; either button leaves the page. Linked already: straight to the project.
  async created() {
    this.stage = "created"
    await nextFrame()
    const prompt = document.querySelector('dialog[open][data-onboarding="hackatime-prompt"]')
    if (!prompt) return this.project()

    const link = prompt.querySelector('.modal__actions [data-onboarding="hackatime-link"]')
    this.listen(link, "click", () => { this.stage = "hackatime-linking" })
    prompt.querySelectorAll('[data-onboarding="hackatime-later"]').forEach((later) => {
      this.listen(later, "click", () => { this.stage = "project" })
    })
    // Escape closes it without leaving: same as later.
    this.listen(prompt, "close", () => this.run(() => this.project()), { once: true })
    this.spot(link)
    await this.say("hackatime-prompt", { fill: { project: prompt.querySelector(".hackatime-prompt__kicker")?.textContent.replace(/ is ready\.$/, "") } })
    await this.say("hackatime-ask")
  }

  // Their project's popup: how Hackatime went (or that it's waiting), what
  // shipping needs, then on to the shop. `returning` is back from Hackatime.
  // `saved` is back from pressing Save on it (the page reloads with the popup
  // open), so the Hackatime part is done: straight on to shipping.
  async project({ returning = false, saved = false } = {}) {
    this.stage = "project"
    const dialog = await this.projectDialog()
    if (!dialog) return this.goToShop()
    this.onClose(dialog)
    // Saving reloads the page; pick up after the Hackatime line, not before it.
    // During the shipping line, a save (or ship) means they're done here: on to the shop.
    let shipping = false
    this.listen(dialog, "submit", () => { this.stage = shipping ? "shop" : "project-saved" }, { once: true })

    this.spot(dialog.querySelector('[data-onboarding="hackatime"]'))
    if (saved) {
      // Nothing to say about Hackatime again.
    } else if (this.hackatimeLinkedValue) {
      await this.say(returning ? "hackatime-linked" : "hackatime-ready")
    } else if (returning) {
      const link = dialog.querySelector('[data-onboarding="hackatime-link"]')
      if ((await this.say("hackatime-failed")) === 0 && link) {
        this.stage = "hackatime-linking"
        return window.location.assign(link.href)
      }
      await this.say("hackatime-later")
    } else {
      await this.say("hackatime-later")
    }

    this.spot(dialog.querySelector(".project-dialog__actions"))
    shipping = true
    await this.say("created-ship")
    dialog.close()
  }

  // Closing their project's popup (or Mr. P being done with it): on to the shop.
  onClose(dialog) {
    this.listen(dialog, "close", () => this.run(() => this.goToShop()), { once: true })
  }

  // The open project popup, or their newest project's, opened.
  async projectDialog() {
    await nextFrame()
    const open = document.querySelector(".project-grid dialog[open]")
    if (open) return open
    const cards = document.querySelectorAll(".project-grid button.project-card:not(.project-card--new)")
    cards[cards.length - 1]?.click()
    await nextFrame()
    return document.querySelector(".project-grid dialog[open]")
  }

  async goToShop() {
    this.stage = "shop"
    // The side nav can't be clicked behind a popup (back from saving, the
    // project's is open again), so close it first.
    await nextFrame()
    document.querySelectorAll(".project-grid dialog[open]").forEach((dialog) => dialog.close())
    this.showScrim(false)
    this.spot(document.querySelector('.side-nav [data-onboarding="shop"]'))
    this.show("go-shop")
    await this.clickOn('.side-nav [data-onboarding="shop"]')
    this.stage = "shop-intro"
  }

  async goToProjects() {
    this.showScrim(false)
    this.spot(document.querySelector('.side-nav [data-onboarding="projects"]'))
    this.show(this.hasProjectsValue ? "go-projects-finish" : "go-projects")
  }

  // The shop, then picking a prize to save for. "Save for this" reloads the
  // page, so the stage is saved first and goalSet() carries on after.
  async shop() {
    this.stage = "shop-intro"
    this.showScrim(true)
    await this.say("shop")

    const save = document.querySelector('[data-onboarding="goal"]')
    if (!save) return this.goToStandings()
    this.stage = "goal"
    this.showScrim(false)
    this.spot(save.closest(".shop-item"))
    this.show("goal")
    await this.clickOn('[data-onboarding="goal"]')
    this.stage = "goal-set"
  }

  async goalSet() {
    this.showScrim(true)
    this.spot(document.querySelector(".shop-item--goal"))
    await this.say("goal-set")
    return this.goToStandings()
  }

  async goToStandings() {
    this.stage = "standings"
    this.showScrim(false)
    this.spot(document.querySelector('.side-nav [data-onboarding="standings"]'))
    this.show("go-standings")
    await this.clickOn('.side-nav [data-onboarding="standings"]')
    this.stage = "standings-intro"
  }

  // The weekly race and its prizes, then the streak counter in the side nav.
  async standings() {
    this.stage = "standings-intro"
    this.showScrim(false)
    this.spot(document.querySelector(".standings__main") || document.querySelector(".standings__head"))
    await this.say("standings")
    this.spot(document.querySelector(".standings-prizes"))
    await this.say("standings-prizes")
    return this.goToStreak()
  }

  // The streak counter in the side nav goes to the streak on Projects.
  async goToStreak() {
    this.stage = "streak"
    this.showScrim(false)
    this.spot(document.querySelector("#streak_link"))
    this.show("go-streak")
    await this.clickOn("#streak_link")
  }

  // Their streak, then each day of this week so far, then what's next.
  async streakTour() {
    this.stage = "streak"
    this.showScrim(false)
    const frame = document.querySelector("turbo-frame#streak")
    if (!frame) return this.finishTour()
    frame.scrollIntoView({ block: "center", behavior: reducedMotion() ? "auto" : "smooth" })
    await frame.loaded?.catch(() => {})
    await nextFrame()

    this.spot(frame.querySelector(".streak-strip") || frame)
    await this.say("streak")
    await this.showLadder(frame)

    const days = [ ...frame.querySelectorAll(".streak-week .streak-day:not(.streak-day--future)") ]
    if (!days.length) {
      await this.say("streak-setup")
      return this.finishTour()
    }
    for (const day of days) {
      const state = [ "done", "rest", "missed", "empty", "today" ].find((name) => day.classList.contains(`streak-day--${name}`))
      if (!state) continue
      // Its label reads "Dec 7 · 1h 04m · Counted".
      const [ date, time ] = (day.getAttribute("aria-label") || "").split(" · ")
      const weekday = new Date(`${day.dataset.date}T12:00`).toLocaleDateString(undefined, { weekday: "long" })
      this.spot(day)
      await this.say(`streak-day-${state}`, { fill: { day: weekday || date, time } })
    }

    this.spot(frame.querySelector(".streak-calendar__next"))
    await this.say("streak-next")

    const lockIn = frame.querySelector('[data-onboarding="lock-in"]')
    if (lockIn) {
      this.spot(lockIn)
      await this.say("lock-in")
    }
    return this.finishTour()
  }

  // Plays the board through every piece, Pawn to Queen, so they see the art
  // they're working toward, then puts their own board back (also when the
  // tour is skipped part way).
  async showLadder(frame) {
    const original = frame.querySelector(".streak-board")
    if (!original) return
    let shown = original
    try {
      for (const template of this.element.querySelectorAll("template[data-board]")) {
        const board = template.content.firstElementChild.cloneNode(true)
        shown.replaceWith(board)
        shown = board
        this.voice.promote()
        await this.say(`piece-${template.dataset.board}`)
      }
    } finally {
      if (shown !== original) shown.replaceWith(original)
    }
  }

  async finishTour() {
    this.unspot()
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
      this.voice.ask()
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
    this.voice.pop()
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
        // A syllable every other step, so it babbles rather than buzzes.
        if (i % 4 === 1) this.voice.blip(full[i - 1])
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

  showMuted() {
    this.mute.textContent = sound.isMuted() ? "sound off" : "sound on"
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

  // Their answer to "made a bot before?" ("0", "1" or "2"), kept so later
  // pages can go easier on first-timers.
  get experience() {
    try { return localStorage.getItem(`${this.key}:experience`) } catch { return this.memoryExperience ?? null }
  }

  set experience(value) {
    this.memoryExperience = String(value)
    try { localStorage.setItem(`${this.key}:experience`, String(value)) } catch { /* kept for this page only */ }
  }
}

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms))
const nextFrame = () => new Promise((resolve) => requestAnimationFrame(() => resolve()))
