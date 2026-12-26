import { Controller } from "@hotwired/stimulus"

// Filters and sorts the offers already on the page, so it costs no search.
export default class extends Controller {
  static targets = ["list", "item", "count", "filter", "order"]
  static values = { unit: String }

  // The browser may restore the controls when someone comes back to the page.
  connect() { this.update() }

  update() {
    const field = this.orderTarget.value
    // Lowest first, except for the rating. Offers that do not say go last.
    const rank = (item) => item.dataset[field] ? Number(item.dataset[field]) * (field === "rating" ? -1 : 1) : Infinity
    const items = [...this.itemTargets].sort((a, b) => rank(a) - rank(b) || 0)
    let shown = 0
    for (const item of items) {
      item.hidden = this.filterTarget.checked && item.dataset.tags !== this.filterTarget.value
      if (!item.hidden) shown += 1
    }
    this.listTarget.append(...items)
    this.countTarget.textContent = `${shown === items.length ? shown : `${shown} จาก ${items.length}`} ${this.unitValue}`
  }
}
