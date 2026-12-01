import { Controller } from "@hotwired/stimulus"

// Marks a `position: sticky; top: 0` element with `is-stuck` while it is
// pinned to the top of the window, so CSS can show what only belongs there.
// CSS cannot ask this itself in every browser yet.
//
//   <div class="today__bar" data-controller="stuck">…</div>
//
// The observer's box starts one pixel below the top of the window. An element
// resting at the very top pokes out of it by that pixel; one still on its way
// up, or scrolled off the bottom, does not touch the top at all.
export default class extends Controller {
  connect() {
    this.observer = new IntersectionObserver(([entry]) => {
      this.element.classList.toggle("is-stuck", entry.intersectionRatio < 1 && entry.boundingClientRect.top < 1)
    }, { rootMargin: "-1px 0px 0px 0px", threshold: 1 })
    this.observer.observe(this.element)
  }

  disconnect() {
    this.observer.disconnect()
    this.element.classList.remove("is-stuck")
  }
}
