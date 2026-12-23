import { Controller } from "@hotwired/stimulus"

// A field of tiny people standing about, seen from a little above, with a
// clearing in the middle for the words. Bring the pointer near and they run to
// it; take it away and they linger, then stroll home.
//
//   <section data-controller="crowd">
//     <canvas data-crowd-target="canvas" aria-hidden="true"></canvas>
//     <div data-crowd-target="clearing">Nobody stands here.</div>
//   </section>
//
// Everybody who runs keeps their place relative to everybody else: the ground
// around the pointer is squeezed, not swapped for one spot. That is what packs
// a tidy crowd with no pushing and shoving to work out between them.
//
// It is decoration, so frames run only while somebody is moving, the element
// is on screen and the tab is in front. Anyone who has asked for less motion
// gets the crowd standing still.
const SPACING = 46      // CSS pixels between neighbours
const REACH = 250       // how far away a person notices the pointer
const SQUEEZE = 0.46    // how tightly runners pack; 1 is not at all
const GAP = 20          // room left around the pointer itself
const RUN = 210         // pixels a second, before each person's own pace
const WALK = 52

const SKIN = ["#f3d3bd", "#e6b592", "#cf9468", "#a9704a", "#7d4e33", "#51321f"]
const HAIR = ["#1d1a19", "#2f211b", "#5b3a26", "#8f5a33", "#c99a56", "#a8a6a2", "#e4e2dd"]
const CLOTH = ["#33373d", "#5f6b78", "#8a3f35", "#c4793f", "#d3aa4c", "#56704f", "#2f5d73", "#8c6a8f", "#f5f3ec", "#b98a80"]
const LEGS = ["#2b2d31", "#454b57", "#6b5d4d", "#37496a", "#8c8577"]
const STYLES = ["short", "short", "long", "long", "afro", "bun", "bald", "cap", "hijab", "turban", "braids", "beard"]
const SHADOW = "rgba(60, 56, 48, 0.13)"

// A repeatable shuffle, so a resize does not hand everybody a new face.
const random = (seed) => () => {
  seed = (seed + 0x6d2b79f5) | 0
  let mixed = Math.imul(seed ^ (seed >>> 15), 1 | seed)
  mixed = (mixed + Math.imul(mixed ^ (mixed >>> 7), 61 | mixed)) ^ mixed

  return ((mixed ^ (mixed >>> 14)) >>> 0) / 4294967296
}

const pick = (list, roll) => list[Math.floor(roll() * list.length)]

export default class extends Controller {
  static targets = ["canvas", "clearing"]

  connect() {
    // Not `this.context` — Stimulus keeps its own there.
    this.pen = this.canvasTarget.getContext("2d")
    this.people = []
    this.pointer = null
    this.seen = false
    this.stillness = window.matchMedia("(prefers-reduced-motion: reduce)")
    this.sync = this.sync.bind(this)
    this.frame = this.frame.bind(this)
    this.follow = this.follow.bind(this)
    this.forget = this.forget.bind(this)

    this.resizes = new ResizeObserver(() => this.resize())
    this.resizes.observe(this.element)
    this.sightings = new IntersectionObserver(([entry]) => {
      this.seen = entry.isIntersecting
      this.sync()
    })
    this.sightings.observe(this.element)

    this.element.addEventListener("pointermove", this.follow)
    this.element.addEventListener("pointerdown", this.follow)
    this.element.addEventListener("pointerleave", this.forget)
    document.addEventListener("visibilitychange", this.sync)
    this.stillness.addEventListener("change", this.sync)
  }

  disconnect() {
    this.resizes.disconnect()
    this.sightings.disconnect()
    this.element.removeEventListener("pointermove", this.follow)
    this.element.removeEventListener("pointerdown", this.follow)
    this.element.removeEventListener("pointerleave", this.forget)
    document.removeEventListener("visibilitychange", this.sync)
    this.stillness.removeEventListener("change", this.sync)
    this.stop()
  }

  follow(event) {
    const box = this.element.getBoundingClientRect()
    this.pointer = { x: event.clientX - box.left, y: event.clientY - box.top }
    this.sync()
  }

  forget() {
    this.pointer = null
    this.sync()
  }

  // The one place that decides whether frames are running.
  sync() {
    if (this.stillness.matches) {
      this.stop()
      this.people.forEach((person) => this.settle(person))
      this.draw()
    } else if (this.seen && !document.hidden) {
      this.request ||= requestAnimationFrame(this.frame)
    } else {
      this.stop()
    }
  }

  stop() {
    cancelAnimationFrame(this.request)
    this.request = null
    this.last = null
  }

  // Stops itself once everybody is standing where they mean to be. The next
  // move of the pointer starts it again.
  frame(now) {
    const elapsed = Math.min((now - (this.last ?? now)) / 1000, 0.05)
    this.last = now

    let busy = elapsed === 0
    for (const person of this.people) busy = this.move(person, elapsed) || busy
    this.draw()

    if (busy) this.request = requestAnimationFrame(this.frame)
    else this.stop()
  }

  resize() {
    const { width, height } = this.element.getBoundingClientRect()
    if (width === 0 || height === 0) return

    this.ratio = window.devicePixelRatio || 1
    this.canvasTarget.width = Math.round(width * this.ratio)
    this.canvasTarget.height = Math.round(height * this.ratio)
    this.width = width
    this.height = height

    this.clear()
    this.gather()
    this.draw()
    this.sync()
  }

  // Measured from the words, so the clearing fits whatever they say.
  clear() {
    const outer = this.element.getBoundingClientRect()
    const inner = this.clearingTarget.getBoundingClientRect()

    this.middle = {
      x: inner.left - outer.left + inner.width / 2,
      y: inner.top - outer.top + inner.height / 2 + 10,
      across: Math.min(inner.width * 0.72 + 30, this.width * 0.6),
      down: inner.height * 0.75 + 56
    }
  }

  // Slanted rows, each person a little off their mark.
  gather() {
    const roll = random(20)
    const rise = SPACING * 0.8
    this.people = []

    for (let row = -1; row * rise < this.height + SPACING; row++) {
      for (let column = -1; column * SPACING < this.width + SPACING; column++) {
        const x = (column + (row % 2) * 0.5) * SPACING + (roll() - 0.5) * 15
        const y = row * rise + column * 5 % rise + (roll() - 0.5) * 11
        const person = this.born(x, y, roll)

        if (this.depth(x, y) >= 1) this.people.push(person)
      }
    }
  }

  born(x, y, roll) {
    const age = roll()
    const child = age < 0.13
    const build = roll()
    const aid = roll()
    const style = pick(STYLES, roll)
    const elder = !child && age > 0.86

    return {
      home: { x, y }, x, y,
      facing: roll() < 0.5 ? -1 : 1,
      stride: roll() * 6,
      moving: 0,
      pace: 0.8 + roll() * 0.45,
      nerve: 0.75 + roll() * 0.4,
      delay: roll() * 0.28,
      linger: 0.9 + roll() * 2.2,
      noticed: 0,
      waited: 99,
      size: child ? 0.66 + roll() * 0.12 : 0.93 + roll() * 0.17,
      girth: child ? 4.6 : 4.6 + build * build * 4,
      skin: pick(SKIN, roll),
      hair: elder ? pick(HAIR.slice(5), roll) : pick(HAIR.slice(0, 5), roll),
      style: child && (style === "beard" || style === "bald") ? "short" : style,
      top: pick(CLOTH, roll),
      scarf: pick(CLOTH, roll),
      legs: pick(LEGS, roll),
      dress: style !== "beard" && roll() < 0.24,
      bare: roll() < 0.3,
      bag: roll() < 0.12,
      wheels: aid < 0.045,
      cane: elder && aid > 0.45,
      blade: aid > 0.045 && aid < 0.07
    }
  }

  // How far out of the clearing a point is: under 1 is inside it.
  depth(x, y) {
    return Math.hypot((x - this.middle.x) / this.middle.across, (y - this.middle.y) / this.middle.down)
  }

  // Slides a point out of the clearing without stacking everybody on its rim.
  clearOf(point) {
    const depth = this.depth(point.x, point.y)
    if (depth >= 1.5 || depth === 0) return point

    const pushed = depth < 1 ? 1 + depth * 0.25 : 1.25 + (depth - 1) * 0.5
    return {
      x: this.middle.x + (point.x - this.middle.x) * pushed / depth,
      y: this.middle.y + (point.y - this.middle.y) * pushed / depth
    }
  }

  // Where somebody would run to, or nothing if the pointer is not near them.
  calling(person) {
    if (!this.pointer) return null

    const across = person.home.x - this.pointer.x
    const down = person.home.y - this.pointer.y
    const distance = Math.hypot(across, down)
    if (distance > REACH * person.nerve) return null

    const packed = (GAP + distance * SQUEEZE) / (distance || 1)
    return this.clearOf({ x: this.pointer.x + across * packed, y: this.pointer.y + down * packed })
  }

  // One step. Answers whether this person still has something to do.
  move(person, elapsed) {
    const call = this.calling(person)
    person.noticed = call ? person.noticed + elapsed : 0
    person.waited = call ? 0 : person.waited + elapsed

    if (call && person.noticed < person.delay) return true
    if (!call && person.waited < person.linger) {
      person.moving = Math.max(0, person.moving - elapsed * 6)
      return true
    }

    const goal = call || person.home
    const across = goal.x - person.x
    const down = goal.y - person.y
    const distance = Math.hypot(across, down)
    if (distance < 1) {
      person.moving = Math.max(0, person.moving - elapsed * 8)
      return person.moving > 0 || Boolean(call && person.noticed < 1)
    }

    const speed = (call ? RUN : WALK) * person.pace * Math.min(1, 0.25 + distance / 45)
    const step = Math.min(distance, speed * elapsed)
    person.x += across / distance * step
    person.y += down / distance * step
    this.skirt(person)

    if (Math.abs(across) > 2) person.facing = Math.sign(across)
    person.stride += step / (call ? 5.2 : 3.6)
    const effort = call ? Math.min(1, distance / 30 + 0.3) : 0.42
    person.moving += (effort - person.moving) * Math.min(1, elapsed * 10)

    return true
  }

  // Nobody cuts across the words, even on the way to somewhere else.
  skirt(person) {
    const depth = this.depth(person.x, person.y)
    if (depth >= 1 || depth === 0) return

    person.x = this.middle.x + (person.x - this.middle.x) / depth
    person.y = this.middle.y + (person.y - this.middle.y) / depth
  }

  settle(person) {
    person.x = person.home.x
    person.y = person.home.y
    person.moving = 0
  }

  // Furthest first, so whoever is in front stands in front.
  draw() {
    const { pen, ratio } = this
    if (!this.width) return

    pen.setTransform(ratio, 0, 0, ratio, 0, 0)
    pen.clearRect(0, 0, this.width, this.height)
    pen.lineCap = "round"
    pen.lineJoin = "round"
    this.people.sort((one, other) => one.y - other.y)

    for (const person of this.people) this.person(person)
  }

  // Feet at the origin, facing right. Everything is a thick line or a dot.
  person(person) {
    const { pen, ratio } = this
    const { size, facing, moving } = person
    const bounce = person.wheels ? 0 : Math.abs(Math.sin(person.stride)) * moving * 2

    const scale = size * ratio
    pen.setTransform(scale, 0, 0, scale, person.x * ratio, person.y * ratio)
    this.line(SHADOW, 4, [-2, 0, -11, -3.5])

    pen.setTransform(scale * facing, 0, 0, scale, person.x * ratio, (person.y - bounce * size) * ratio)
    if (person.wheels) this.seated(person)
    else this.standing(person)
  }

  standing(person) {
    const { pen } = this
    const { moving, stride, girth } = person
    const swing = Math.sin(stride) * moving
    const lean = moving * 2.6
    const hip = -10
    const shoulder = -17.5

    this.leg(person, -swing, moving, person.blade)
    this.arm(person, swing, lean, shoulder, moving)
    this.leg(person, swing, moving, false)

    if (person.dress) {
      pen.fillStyle = person.top
      pen.beginPath()
      pen.moveTo(lean - 1.6, shoulder)
      pen.lineTo(lean + 1.6, shoulder)
      pen.lineTo(girth * 0.72 + Math.max(swing, 0), hip + 5)
      pen.lineTo(-girth * 0.72 + Math.min(-Math.abs(swing), 0), hip + 5)
      pen.fill()
    }
    this.line(person.top, girth, [0, hip - 0.5, lean, shoulder + girth * 0.3])
    if (person.bag) this.line(person.scarf, 3.6, [-girth * 0.55 + lean * 0.4, hip - 1, -girth * 0.55 + lean * 0.8, shoulder + 3])

    this.arm(person, -swing, lean, shoulder, moving)
    if (person.cane) this.line("#5a4a3c", 0.9, [4.4 + lean, -10, 5.2 + lean + swing, 0])
    this.head(person, lean * 1.35, shoulder - 4.2)
  }

  // A running leg bends at the knee as it comes through; a standing one is
  // just straight.
  leg(person, swing, moving, blade) {
    const foot = swing * 6
    const lift = Math.max(0, -swing) * 4 * moving
    const apart = (1 - moving) * (swing < 0 || blade ? -1.4 : 1.4)
    const knee = foot * 0.45 + moving * 1.6

    const colour = person.dress || person.bare ? person.skin : person.legs
    this.line(colour, 2.5, [apart * 0.8, -10, knee + apart, -5 - lift * 0.3])
    this.line(blade ? "#8b9096" : colour, blade ? 1.2 : 2.3, [knee + apart, -5 - lift * 0.3, foot + apart, -1 - lift])
    this.line(blade ? "#8b9096" : "#2a2826", 1.7, [foot + apart, -0.7 - lift, foot + apart + 1.6, -0.7 - lift])
  }

  arm(person, swing, lean, shoulder, moving) {
    const side = moving < 0.1 ? Math.sign(swing || 1) * person.girth * 0.42 : 0
    const elbow = { x: lean + side + swing * 3.4, y: shoulder + 4.6 }
    const hand = { x: elbow.x + moving * 3.2 + swing, y: elbow.y + 4 - moving * 4 }

    this.line(person.top, 2, [lean + side * 0.7, shoulder + 1.2, elbow.x, elbow.y])
    this.line(person.skin, 1.7, [elbow.x, elbow.y, hand.x, hand.y])
  }

  seated(person) {
    const { pen } = this
    const lean = person.moving * 2
    const push = Math.sin(person.stride * 0.6) * person.moving * 2.5

    this.line(person.legs, 2.6, [-1, -7.5, 4.5, -7.5, 5.6, -2.6])
    this.line("#2a2826", 1.7, [5.6, -2, 7.4, -2])
    this.line("#4b4f55", 1, [-3.6, -14, -3.2, -6.5, 5, -5.5])
    this.line(person.top, person.girth, [-0.8, -8.6, lean, -13.6])
    this.head(person, lean * 1.3, -19.4)
    this.line(person.top, 2, [lean, -14, 2.2 + push, -10.4])
    this.line(person.skin, 1.7, [2.2 + push, -10.4, 2.6 + push, -8.4])

    pen.strokeStyle = "#3b3e43"
    pen.lineWidth = 1.2
    pen.beginPath()
    pen.arc(-0.6, -5, 4.8, 0, Math.PI * 2)
    pen.moveTo(6.4, -1.4)
    pen.arc(5, -1.4, 1.4, 0, Math.PI * 2)
    pen.stroke()
    this.dot("#3b3e43", -0.6, -5, 0.9)
  }

  // Hair that falls behind goes down before the face, and the rest after it.
  head(person, x, y) {
    const { style, hair, scarf, skin } = person

    this.line(skin, 2, [x - 0.2, y + 4, x, y + 1])
    if (style === "afro") this.dot(hair, x - 0.4, y - 0.9, 4.4)
    if (style === "long") this.line(hair, 4, [x - 1, y - 0.6, x - 1.8, y + 4])
    if (style === "braids") this.line(hair, 1.6, [x - 2.2, y, x - 3.4, y + 6.5])
    if (style === "bun") this.dot(hair, x - 2.4, y - 2.8, 1.8)
    if (style === "hijab") this.line(scarf, 5.6, [x - 0.6, y - 0.3, x - 0.9, y + 3.4])

    this.dot(skin, x, y, 2.9)
    if (style === "hijab") this.crown(scarf, x, y, 3.2, 0.1)
    else if (style === "turban") this.line(scarf, 3.4, [x - 1.7, y - 2, x + 1.2, y - 2.5])
    else if (style === "cap") {
      this.crown(scarf, x, y, 3.1, 0)
      this.line(scarf, 1.2, [x + 1, y - 0.9, x + 4.4, y - 0.7])
    } else if (style !== "bald") this.crown(hair, x, y, 3.1, 0)
    if (style === "beard" || style === "turban") this.line(hair, 1.9, [x + 0.2, y + 2, x + 1.7, y + 1.5])
  }

  // The top and back of a head: what hair, a cap or a scarf covers.
  crown(colour, x, y, radius, drop) {
    const { pen } = this
    pen.fillStyle = colour
    pen.beginPath()
    pen.arc(x, y, radius, Math.PI * (0.72 - drop), Math.PI * 1.88)
    pen.fill()
  }

  line(colour, width, points) {
    const { pen } = this
    pen.strokeStyle = colour
    pen.lineWidth = width
    pen.beginPath()
    pen.moveTo(points[0], points[1])
    for (let index = 2; index < points.length; index += 2) pen.lineTo(points[index], points[index + 1])
    pen.stroke()
  }

  dot(colour, x, y, radius) {
    const { pen } = this
    pen.fillStyle = colour
    pen.beginPath()
    pen.arc(x, y, radius, 0, Math.PI * 2)
    pen.fill()
  }
}
