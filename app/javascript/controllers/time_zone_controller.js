import { Controller } from "@hotwired/stimulus"

// Tells the server the browser's time zone once, so streak days start and end
// at their own midnight (TimeZonesController).
export default class extends Controller {
  static values = { url: String, known: Boolean }

  connect() {
    if (this.knownValue) return
    const zone = Intl.DateTimeFormat().resolvedOptions().timeZone
    if (!zone) return
    fetch(this.urlValue, {
      method: "PATCH",
      headers: { "X-CSRF-Token": document.querySelector("meta[name=csrf-token]")?.content, "Content-Type": "application/x-www-form-urlencoded" },
      credentials: "same-origin",
      body: new URLSearchParams({ time_zone: zone })
    }).catch(() => {})
    this.knownValue = true
  }
}
