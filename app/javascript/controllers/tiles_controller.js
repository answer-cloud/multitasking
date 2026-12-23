import { Controller } from "@hotwired/stimulus"

// A Truchet maze that keeps redrawing itself. Every square holds two
// quarter-circle arcs joining the midpoints of its sides; a quarter turn joins
// them to different neighbours, so the paths across the whole grid change.
//
//   <div class="tiles" data-controller="tiles" aria-hidden="true">
//     <canvas class="tiles__canvas" data-tiles-target="canvas"></canvas>
//   </div>
//
// The canvas draws the lines only, in the element's own `color`. CSS paints the
// ground — so both colours stay tokens, and without JavaScript the block is
// still there, flat.
//
// It is decoration, so it costs nothing when nobody is looking: frames run only
// while the element is on screen and the tab is in front. Anyone who has asked
// for less motion gets one still frame.
const QUARTER = Math.PI / 2

// A small integer hash of column and row, as a number from 0 up to 1. It is
// what gives each square its own clock without storing anything per square.
const hash = (column, row) => {
  let mixed = Math.imul(column, 374761393) + Math.imul(row, 668265263)
  mixed = Math.imul(mixed ^ (mixed >>> 13), 1274126177)

  return ((mixed ^ (mixed >>> 16)) >>> 0) / 4294967296
}

const ease = (progress) => progress < 0.5 ? 4 * progress ** 3 : 1 - (-2 * progress + 2) ** 3 / 2

export default class extends Controller {
  static targets = ["canvas"]
  static values = {
    cell: { type: Number, default: 64 },      // CSS pixels a square aims for
    period: { type: Number, default: 7000 },  // one rest and one turn, in ms
    turn: { type: Number, default: 900 }      // the turn's share of that, in ms
  }

  connect() {
    // Not `this.context` — Stimulus keeps its own there.
    this.pen = this.canvasTarget.getContext("2d")
    this.time = 0
    this.seen = false
    this.stillness = window.matchMedia("(prefers-reduced-motion: reduce)")
    this.sync = this.sync.bind(this)
    this.frame = this.frame.bind(this)

    // Both observers report once as soon as they start, which is what draws
    // the first frame.
    this.resizes = new ResizeObserver(() => this.resize())
    this.resizes.observe(this.element)
    this.sightings = new IntersectionObserver(([entry]) => {
      this.seen = entry.isIntersecting
      this.sync()
    })
    this.sightings.observe(this.element)

    document.addEventListener("visibilitychange", this.sync)
    this.stillness.addEventListener("change", this.sync)
  }

  disconnect() {
    this.resizes.disconnect()
    this.sightings.disconnect()
    document.removeEventListener("visibilitychange", this.sync)
    this.stillness.removeEventListener("change", this.sync)
    this.stop()
  }

  // The one place that decides whether frames are running.
  sync() {
    if (this.seen && !document.hidden && !this.stillness.matches) {
      this.request ||= requestAnimationFrame(this.frame)
    } else {
      this.stop()
    }

    if (this.stillness.matches) this.draw(0)
  }

  stop() {
    cancelAnimationFrame(this.request)
    this.request = null
  }

  frame(now) {
    this.draw(now)
    this.request = requestAnimationFrame(this.frame)
  }

  // The backing store is sized in device pixels, so the lines stay sharp on a
  // dense screen. Squares divide the width exactly — an arc that stops short
  // of the edge reads as a mistake — and the last row runs off the bottom.
  resize() {
    const { width, height } = this.element.getBoundingClientRect()
    if (width === 0 || height === 0) return

    this.ratio = window.devicePixelRatio || 1
    this.canvasTarget.width = Math.round(width * this.ratio)
    this.canvasTarget.height = Math.round(height * this.ratio)

    this.columns = Math.max(1, Math.round(width / this.cellValue))
    this.size = width / this.columns
    this.rows = Math.ceil(height / this.size)

    this.draw(this.time)
  }

  // Every arc goes into one path and is stroked once.
  draw(time) {
    if (!this.size) return

    const { pen, ratio, size } = this
    const half = size / 2
    this.time = time

    pen.setTransform(1, 0, 0, 1, 0, 0)
    pen.clearRect(0, 0, this.canvasTarget.width, this.canvasTarget.height)
    pen.beginPath()

    for (let row = 0; row < this.rows; row++) {
      for (let column = 0; column < this.columns; column++) {
        const angle = this.angle(column, row, time)
        const cos = Math.cos(angle) * ratio
        const sin = Math.sin(angle) * ratio

        pen.setTransform(cos, sin, -sin, cos, (column * size + half) * ratio, (row * size + half) * ratio)
        pen.moveTo(0, -half)
        pen.arc(-half, -half, half, 0, QUARTER)
        pen.moveTo(0, half)
        pen.arc(half, half, half, Math.PI, Math.PI + QUARTER)
      }
    }

    pen.setTransform(ratio, 0, 0, ratio, 0, 0)
    pen.lineWidth = size * 0.16
    pen.lineCap = "round"
    pen.strokeStyle = getComputedStyle(this.element).color
    pen.stroke()
  }

  // Where a square has got to. It rests for most of its cycle, then eases
  // through one quarter turn. The second hash sets which way it starts out —
  // without it every square would begin the same way up, and the still frame
  // would be a plain grid of circles.
  angle(column, row, time) {
    const cycles = time / this.periodValue + hash(column, row)
    const whole = Math.floor(cycles)
    const rest = 1 - this.turnValue / this.periodValue
    const moving = Math.max(0, cycles - whole - rest) / (1 - rest)
    const start = hash(row + 57, column + 113) < 0.5 ? 0 : 1

    return (start + whole % 4 + ease(moving)) * QUARTER
  }
}
