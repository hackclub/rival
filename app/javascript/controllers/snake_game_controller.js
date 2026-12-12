import { Controller } from "@hotwired/stimulus"
import { SnakeGame } from "games/snake"

const SPEEDS = { 1: 220, 2: 150, 4: 90, max: 50 }
const BEST_KEY = "rival:snake:best:8"
const NUMBER = new Intl.NumberFormat("en")
const wait = (ms) => new Promise((resolve) => setTimeout(resolve, ms))
const DIRECTIONS = {
  ArrowUp: [0, -1], w: [0, -1],
  ArrowDown: [0, 1], s: [0, 1],
  ArrowLeft: [-1, 0], a: [-1, 0],
  ArrowRight: [1, 0], d: [1, 0]
}

export default class extends Controller {
  static targets = [
    "board", "cells", "score", "length", "best", "status", "statusText",
    "pause", "modeButton", "dpad", "overlay", "overlayTitle", "overlayText", "announcer"
  ]

  connect() {
    this.speed = SPEEDS[2]
    this.paused = window.matchMedia("(prefers-reduced-motion: reduce)").matches
    this.inView = false
    this.runId = 0
    this.looping = false
    this.mode = "bot"
    this.best = readBest()
    this.newGame()

    this.observer = new IntersectionObserver(([entry]) => {
      this.inView = entry.isIntersecting
      this.sync()
    })
    this.observer.observe(this.boardTarget)
  }

  disconnect() {
    this.observer?.disconnect()
    clearTimeout(this.restartTimer)
    this.runId++
  }

  restart() {
    this.newGame()
    this.paused = false
    this.announce(this.mode === "bot" ? "New game. The bot is playing." : "New game. Your turn.")
    this.sync()
  }

  togglePause() {
    this.paused = !this.paused
    this.sync()
  }

  setSpeed({ target }) {
    this.speed = SPEEDS[target.value] ?? SPEEDS[2]
  }

  setMode() {
    clearTimeout(this.restartTimer)
    this.mode = this.mode === "bot" ? "player" : "bot"
    if (this.game.over) this.newGame()
    this.paused = false
    this.announce(this.mode === "player" ? "Your turn. Use the arrow keys or direction buttons." : "The bot is playing.")
    this.sync()
  }

  move({ currentTarget }) {
    if (this.mode !== "player") return
    this.game.setDirection(directionFor(currentTarget.dataset.direction))
  }

  keyDown(event) {
    if (this.mode !== "player" || !this.shouldRun) return
    const direction = DIRECTIONS[event.key] ?? DIRECTIONS[event.key.toLowerCase()]
    if (!direction) return
    event.preventDefault()
    this.game.setDirection(direction)
  }

  sync() {
    this.renderStatus()
    if (this.shouldRun && !this.looping) this.loop()
  }

  get shouldRun() {
    return !this.paused && !this.game.over && this.inView && !document.hidden &&
      this.element.checkVisibility({ visibilityProperty: true })
  }

  newGame() {
    this.runId++
    this.looping = false
    clearTimeout(this.restartTimer)
    this.game = new SnakeGame()
    this.render()
  }

  async loop() {
    const runId = this.runId
    this.looping = true
    while (runId === this.runId && this.shouldRun) {
      await wait(this.speed)
      if (runId !== this.runId) return
      if (!this.shouldRun) break
      this.game.step(this.mode === "player" ? this.game.nextInDirection() : undefined)
      this.render()
      if (this.game.over) this.finish()
    }
    if (runId === this.runId) {
      this.looping = false
      this.renderStatus()
    }
  }

  finish() {
    const appleCount = NUMBER.format(this.game.score)
    const apples = this.game.score === 1 ? "apple" : "apples"
    const message = this.game.won
      ? `You reached the ${appleCount}-apple goal.`
      : `${this.mode === "bot" ? "The bot" : "You"} ate ${appleCount} ${apples}.`
    this.overlayTextTarget.textContent = message
    this.overlayTitleTarget.textContent = this.game.won ? "Nice run!" : "Game over"
    this.overlayTarget.hidden = false
    this.announce(this.game.won ? message : `Game over. ${message}`)
    if (this.mode === "bot") {
      this.restartTimer = setTimeout(() => {
        if (this.mode === "bot") this.restart()
      }, 1800)
    }
    this.sync()
  }

  render() {
    const cells = this.cellsTarget.children
    for (const cell of cells) cell.className = "snake__cell"
    for (let index = this.game.body.length - 1; index >= 0; index--) {
      cells[this.game.body[index]]?.classList.add(index === 0 ? "is-head" : "is-body")
    }
    if (this.game.food !== null) cells[this.game.food]?.classList.add("is-food")

    if (this.game.score > this.best) {
      this.best = this.game.score
      writeBest(this.best)
    }
    this.scoreTarget.textContent = NUMBER.format(this.game.score)
    this.lengthTarget.textContent = NUMBER.format(this.game.body.length)
    this.bestTarget.textContent = NUMBER.format(this.best)
    this.boardTarget.setAttribute("aria-label", `Snake board, 8 by 8. ${this.game.body.length} segments, ${this.game.score} apples eaten.`)
    this.overlayTarget.hidden = !this.game.over
  }

  renderStatus() {
    let text, state
    if (this.game.over) [text, state] = [this.game.won ? "10 apples collected!" : "Game over.", "over"]
    else if (this.paused) [text, state] = [this.game.score ? "Paused." : "Ready when you are.", "paused"]
    else [text, state] = this.mode === "bot" ? ["The bot is chasing an apple…", "thinking"] : ["Your turn.", "thinking"]

    this.statusTextTarget.textContent = text
    this.statusTarget.dataset.state = state
    this.pauseTarget.textContent = this.paused ? "Play" : "Pause"
    this.pauseTarget.disabled = this.game.over
    this.modeButtonTarget.textContent = this.mode === "bot" ? "Play myself" : "Let bot play"
    this.dpadTarget.hidden = this.mode !== "player"
  }

  announce(text) {
    this.announcerTarget.textContent = text
  }
}

function directionFor(name) {
  return { up: [0, -1], down: [0, 1], left: [-1, 0], right: [1, 0] }[name]
}

function readBest() {
  try {
    return Number(localStorage.getItem(BEST_KEY)) || 0
  } catch {
    return 0
  }
}

function writeBest(score) {
  try {
    localStorage.setItem(BEST_KEY, String(score))
  } catch {
    // Ignore unavailable storage.
  }
}
