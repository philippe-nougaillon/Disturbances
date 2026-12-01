import { Controller } from "@hotwired/stimulus"

// Page de l'assistant : envoi de la question par la touche Entrée, message d'attente pendant la recherche,
// et défilement jusqu'à la réponse quand elle arrive.
export default class extends Controller {
  static targets = ["question", "submit", "waiting", "exchange"]

  // Entrée envoie la question, comme le bouton ; Maj + Entrée va à la ligne. Rien ne part pendant une recherche.
  send(event) {
    if (event.key !== "Enter" || event.shiftKey || event.isComposing) return

    event.preventDefault()
    if (this.questionTarget.readOnly || this.questionTarget.value.trim() === "") return

    this.questionTarget.form.requestSubmit(this.submitTarget)
  }

  wait() {
    this.waitingTarget.classList.remove("hidden")
    this.questionTarget.readOnly = true
  }

  // Le formulaire est remplacé avec la réponse : le curseur revient dans le champ de la question.
  questionTargetConnected(field) {
    if (this.hasExchangeTarget) field.focus()
  }

  exchangeTargetConnected(exchange) {
    exchange.scrollIntoView({ behavior: "smooth", block: "start" })
  }
}
