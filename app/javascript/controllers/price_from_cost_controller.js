import { Controller } from "@hotwired/stimulus"

// Admin shop form: fills the pawn price from what the item costs us, at the
// app's dollars-per-pawn rule (Economy::PAWN_DOLLARS), until the admin types
// a price of their own.
export default class extends Controller {
  static targets = ["cost", "price"]
  static values = { dollars: Number }

  connect() {
    this.custom = this.priceTarget.value !== "" && this.priceTarget.value !== String(this.suggested())
  }

  fill() {
    const price = this.suggested()
    if (!this.custom && price) this.priceTarget.value = price
  }

  edited() {
    this.custom = this.priceTarget.value !== "" && this.priceTarget.value !== String(this.suggested())
  }

  suggested() {
    const cost = parseFloat(this.costTarget.value)
    return cost > 0 ? Math.ceil(cost / this.dollarsValue) : null
  }
}
