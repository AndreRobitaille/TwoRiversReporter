import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["frame"]

  connect() {
    this.load()
  }

  load() {
    if (this.element.open) this.frameTarget.loading = "eager"
  }
}
