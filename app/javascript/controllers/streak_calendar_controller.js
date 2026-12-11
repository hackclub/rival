import { Controller } from "@hotwired/stimulus"

// The week and month share the same dates, including weeks spanning two months.
export default class extends Controller {
  static targets = ["day", "summary"]

  select({ currentTarget }) {
    const date = currentTarget.dataset.date
    const day = this.dayTargets.find(input => date ? input.value === date : input.defaultChecked)
    day.checked = true
    this.summaryTarget.textContent = day.dataset.summary
  }

  change({ target }) {
    this.summaryTarget.textContent = target.dataset.summary
  }
}
