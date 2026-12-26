import { Controller } from "@hotwired/stimulus"

// Filters and sorts the offers already on the page, so it costs no search.
export default class extends Controller {
  static targets = ["list", "item", "count", "direct", "order"]

  // The browser may restore the controls when someone comes back to the page.
  connect() { this.update() }

  update() {
    const field = this.orderTarget.value
    const value = (item) => item.dataset[field] ? Number(item.dataset[field]) : Infinity
    const items = [...this.itemTargets].sort((a, b) => value(a) - value(b) || 0)
    let shown = 0
    for (const item of items) {
      item.hidden = this.directTarget.checked && item.dataset.stops !== "0"
      if (!item.hidden) shown += 1
    }
    this.listTarget.append(...items)
    this.countTarget.textContent = shown === items.length ? `${shown} เที่ยวบิน` : `${shown} จาก ${items.length} เที่ยวบิน`
  }
}
