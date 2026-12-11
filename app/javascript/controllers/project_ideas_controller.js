import { Controller } from "@hotwired/stimulus"

// "Need an idea?" in the new-project popup (ProjectIdeas). A game's button
// fills in one of its starter ideas, the next one on each click; shuffle
// picks any other. It only fills the fields, so they can make it their own:
// the name is selected, ready to type over.
export default class extends Controller {
  static targets = ["name", "description", "game"]
  static values = { ideas: Object } // { "Wordle": [{ name, description }, ...], ... }

  pick({ params: { game } }) {
    const ideas = this.ideasValue[game] || []
    if (ideas.length === 0) return
    const current = ideas.findIndex((idea) => idea.name === this.nameTarget.value)
    this.fill(ideas[(current + 1) % ideas.length], game)
  }

  shuffle() {
    const all = Object.entries(this.ideasValue).flatMap(([ game, ideas ]) => ideas.map((idea) => ({ ...idea, game })))
    const others = all.filter((idea) => idea.name !== this.nameTarget.value)
    const idea = others[Math.floor(Math.random() * others.length)]
    if (idea) this.fill(idea, idea.game)
  }

  fill(idea, game) {
    this.set(this.nameTarget, idea.name)
    this.set(this.descriptionTarget, idea.description)
    this.gameTargets.forEach((button) => {
      button.setAttribute("aria-pressed", String(button.dataset.projectIdeasGameParam === game))
    })
    this.nameTarget.focus()
    this.nameTarget.select()
  }

  // Sends input too, so anything watching the field (Mr. P) sees it filled.
  set(field, value) {
    field.value = value
    field.dispatchEvent(new Event("input", { bubbles: true }))
  }
}
