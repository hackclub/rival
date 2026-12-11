import { Controller } from "@hotwired/stimulus"
import * as sound from "lib/sound"

// The side nav's sound switch (shared/_side_nav): turns all of Rival's
// sounds on or off: Mr. P's voice, clicks and typing alike. aria-pressed
// means "sound is on"; Mr. P's own switch stays in step through lib/sound.
export default class extends Controller {
  connect() {
    this.render()
    this.stop = sound.onMutedChange(() => this.render())
  }

  disconnect() {
    this.stop?.()
  }

  toggle() {
    sound.setMuted(!sound.isMuted())
  }

  render() {
    this.element.setAttribute("aria-pressed", String(!sound.isMuted()))
  }
}
