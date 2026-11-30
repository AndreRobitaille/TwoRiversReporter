import { Controller } from "@hotwired/stimulus"

const disclosureSelector = "details[data-disclosure-history-key]"

export default class extends Controller {
  connect() {
    const saved = history.state?.disclosures
    if (saved?.documentTime !== performance.timeOrigin) return

    for (const disclosure of this.element.querySelectorAll(disclosureSelector)) {
      const open = saved.states[disclosure.dataset.disclosureHistoryKey]
      if (typeof open === "boolean") disclosure.open = open
    }
  }

  remember({ target }) {
    if (!target.matches(disclosureSelector)) return

    const saved = history.state?.disclosures
    const states = saved?.documentTime === performance.timeOrigin ? saved.states : {}
    // A new document starts with the server's defaults. Back and Forward in
    // this document can reopen disclosures in freshly fetched HTML.
    history.replaceState({
      ...history.state,
      disclosures: {
        documentTime: performance.timeOrigin,
        states: { ...states, [target.dataset.disclosureHistoryKey]: target.open }
      }
    }, "")
  }
}
