// The same drawbridge as in the app window. Without this script the page shows it closed.
const hero = document.querySelector('.hero')
const demo = document.querySelector('.demo')
const output = demo.querySelector('output')
const road = document.querySelector('#deck')
const stays = document.querySelector('.stays')
const lampRow = document.querySelector('.lamps')
const lamps = [...document.querySelectorAll('.lamps circle')]
const reduced = matchMedia('(prefers-reduced-motion: reduce)').matches

const DECK = 178
const TOP = 24
const LEFT = 150
const RIGHT = 890
const PYLONS = [350, 690]
const LEAF = (PYLONS[1] - PYLONS[0]) / 2
const RAISED = 0.72
let angle = 0
let frame = 0
let timers = []

function draw() {
  const point = (pylon, distance, toCenter) => {
    const direction = (pylon === 0) === toCenter ? 1 : -1
    const turn = toCenter ? angle : 0
    return `${PYLONS[pylon] + direction * distance * Math.cos(turn)} ${DECK - distance * Math.sin(turn)}`
  }
  let roadPath = ''
  let staysPath = ''
  for (const pylon of [0, 1]) {
    const side = pylon === 0 ? PYLONS[0] - LEFT : RIGHT - PYLONS[1]
    const x = PYLONS[pylon]
    for (let step = 1; step <= 6; step++) {
      for (const [length, toCenter] of [[side, false], [LEAF, true]]) {
        staysPath += `M${x} ${TOP + (6 - step) * 11}L${point(pylon, length * (step / 6) * 0.95, toCenter)}`
      }
    }
    roadPath += `M${point(pylon, side, false)}L${x} ${DECK}L${point(pylon, LEAF, true)}M${x} 222V${TOP}`
  }
  road.setAttribute('d', roadPath)
  stays.setAttribute('d', staysPath)
}

function move(target, done) {
  cancelAnimationFrame(frame)
  const start = angle
  if (reduced || start === target) {
    angle = target
    draw()
    done()
    return
  }
  const began = performance.now()
  const tick = (now) => {
    const time = Math.min(1, Math.max(0, now - began) / 900)
    angle = start + (target - start) * time * time * (3 - 2 * time)
    draw()
    if (time < 1) frame = requestAnimationFrame(tick)
    else done()
  }
  frame = requestAnimationFrame(tick)
}

function show(input) {
  const mode = input.value
  const open = mode === 'files' || mode === 'photos'
  hero.dataset.mode = mode
  output.querySelector('strong').textContent = input.dataset.title
  output.querySelector('span').textContent = input.dataset.hint
  timers.forEach(clearTimeout)
  lamps.forEach((lamp) => lamp.classList.remove('lit'))
  if (!open || angle > 0) lampRow.style.opacity = 0
  move(open ? 0 : RAISED, () => {
    if (!open) return
    lampRow.style.opacity = 1
    timers = lamps.map((lamp, i) => setTimeout(() => lamp.classList.add('lit'), reduced ? 0 : 90 * i))
  })
}

demo.addEventListener('change', (event) => show(event.target))
if (!reduced) angle = RAISED
draw()
show(demo.querySelector('input:checked'))
