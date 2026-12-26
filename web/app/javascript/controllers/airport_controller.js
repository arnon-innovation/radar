import { Controller } from "@hotwired/stimulus"

// Suggests airports while typing (the ARIA combobox pattern). Without it the form still works: the server picks the best match.
export default class extends Controller {
  static targets = ["input", "list"]
  static values = { url: String }

  disconnect() { this.stop() }

  select() { this.inputTarget.select() }

  search() {
    this.stop()
    const text = this.inputTarget.value.trim()
    if (!text) return this.close()

    this.timer = setTimeout(() => this.load(text), 150)
  }

  async load(text) {
    this.request = new AbortController()
    try {
      const response = await fetch(`${this.urlValue}?q=${encodeURIComponent(text)}`, { signal: this.request.signal })
      this.show(response.ok ? await response.json() : [])
    } catch (error) {
      if (error.name !== "AbortError") this.close()
    }
  }

  show(airports) {
    this.listTarget.replaceChildren(...airports.map((airport, index) => {
      const option = document.createElement("li")
      option.id = `${this.listTarget.id}_${index}`
      option.setAttribute("role", "option")
      option.dataset.text = airport.text
      const detail = document.createElement("small")
      detail.textContent = airport.detail
      option.append(airport.text, detail)
      // Before the field loses the focus, which closes the list.
      option.addEventListener("mousedown", (event) => { event.preventDefault(); this.choose(option) })
      return option
    }))
    this.listTarget.hidden = airports.length === 0
    this.inputTarget.setAttribute("aria-expanded", String(airports.length > 0))
    this.activate(null)
  }

  key(event) {
    const options = [...this.listTarget.children]
    if (this.listTarget.hidden || event.isComposing) return

    const index = options.indexOf(this.active)
    if (event.key === "ArrowDown") this.activate(options[(index + 1) % options.length])
    else if (event.key === "ArrowUp") this.activate(options[index <= 0 ? options.length - 1 : index - 1])
    else if (event.key === "Enter" && this.active) this.choose(this.active)
    else if (event.key === "Escape") this.close()
    else return
    event.preventDefault()
  }

  activate(option) {
    this.active?.removeAttribute("aria-selected")
    this.active = option
    option?.setAttribute("aria-selected", "true")
    if (option) this.inputTarget.setAttribute("aria-activedescendant", option.id)
    else this.inputTarget.removeAttribute("aria-activedescendant")
  }

  choose(option) {
    this.inputTarget.value = option.dataset.text
    this.close()
  }

  close() {
    this.stop()
    this.show([])
  }

  stop() {
    clearTimeout(this.timer)
    this.request?.abort()
  }
}
