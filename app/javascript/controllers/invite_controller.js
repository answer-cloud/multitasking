import { Controller } from "@hotwired/stimulus"

// Asks for an invite. Opening and closing belong to `dropdown`; this one puts
// the cursor in the first field and sends the form.
//
//   <div data-controller="dropdown invite" data-invite-organization-value="3">
//     <button data-action="dropdown#toggle invite#focus" data-dropdown-target="button">Invite only</button>
//     <form data-dropdown-target="menu" data-invite-target="form" data-action="invite#send" hidden>
//       <input type="email" name="email" data-invite-target="first" required>
//       <button data-invite-target="submit">Ask</button>
//     </form>
//     <p data-invite-target="status" role="status"></p>
//   </div>
//
// It goes to answer.cloud's form inbox, because this page is also published
// there as a static site with no Rails behind it (script/build-site). On that
// site answer.cloud sets `window.aeoSettings`, and its ids win; anywhere else
// the request is filed under the organization alone.
//
// Once a request is in, it dispatches `invite:sent` for whatever else on the
// page wants to mark the moment.
const ENDPOINT = "https://app.answer.cloud/api/form_submissions"

export default class extends Controller {
  static targets = ["form", "first", "submit", "status"]
  static values = { organization: Number }

  focus() {
    if (!this.formTarget.hidden) this.firstTarget.focus()
  }

  async send(event) {
    event.preventDefault()
    if (this.submitTarget.disabled) return

    this.submitTarget.disabled = true
    this.statusTarget.textContent = "Sending…"

    try {
      const response = await fetch(ENDPOINT, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(this.request)
      })
      if (!response.ok) throw new Error(`Invite request failed: ${response.status}`)

      this.formTarget.reset()
      this.statusTarget.textContent = "Got it."
      this.dispatch("sent")
    } catch {
      this.statusTarget.textContent = "That didn’t send. Try again."
    } finally {
      this.submitTarget.disabled = false
    }
  }

  get request() {
    const hosted = window.aeoSettings || {}
    const fields = Object.fromEntries(new FormData(this.formTarget))

    return {
      organization_id: hosted.organization_id || this.organizationValue,
      ...(hosted.site_id && { site_id: hosted.site_id, site_origin: window.location.origin }),
      form: { name: "Done invite request", fields }
    }
  }
}
