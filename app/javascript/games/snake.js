const SIZE = 8
const CELL_COUNT = SIZE * SIZE
const DIRECTIONS = [[1, 0], [0, 1], [-1, 0], [0, -1]]
const APPLE_GOAL = 10

export class SnakeGame {
  body = [4 * SIZE + 3, 4 * SIZE + 2, 4 * SIZE + 1]
  score = 0
  food = null
  over = false
  won = false
  direction = [1, 0]

  constructor(random = Math.random) {
    this.random = random
    this.spawnFood()
  }

  step(next = this.chooseMove()) {
    if (this.over) return

    if (next === null) {
      this.over = true
      return
    }

    const eating = next === this.food
    const collisionBody = eating ? this.body : this.body.slice(0, -1)
    if (collisionBody.includes(next)) {
      this.over = true
      return
    }

    const previousHead = this.body[0]
    this.direction = [next % SIZE - previousHead % SIZE, Math.floor(next / SIZE) - Math.floor(previousHead / SIZE)]
    this.body.unshift(next)
    if (eating) {
      this.score++
      if (this.score >= APPLE_GOAL || this.body.length === CELL_COUNT) {
        this.over = true
        this.won = true
      } else {
        this.spawnFood()
      }
    } else {
      this.body.pop()
    }
  }

  nextInDirection() {
    const row = Math.floor(this.body[0] / SIZE) + this.direction[1]
    const col = this.body[0] % SIZE + this.direction[0]
    return row < 0 || row >= SIZE || col < 0 || col >= SIZE ? null : row * SIZE + col
  }

  setDirection(direction) {
    if (direction[0] === -this.direction[0] && direction[1] === -this.direction[1]) return false
    this.direction = direction
    return true
  }

  chooseMove() {
    const head = this.body[0]
    const foodPath = findPath(head, this.food, new Set(this.body.slice(0, -1)))
    if (foodPath?.length && this.isSafeFoodPath(foodPath)) return foodPath[0]

    // If chasing food would box the snake in, follow its moving tail until a
    // safer route opens up.
    const tail = this.body.at(-1)
    const tailPath = findPath(head, tail, new Set(this.body.slice(1, -1)))
    if (tailPath?.length) return tailPath[0]

    return this.safestNeighbor()
  }

  isSafeFoodPath(path) {
    const body = [...this.body]
    for (const next of path) {
      const eating = next === this.food
      const blocked = eating ? body : body.slice(0, -1)
      if (blocked.includes(next)) return false
      body.unshift(next)
      if (!eating) body.pop()
    }
    return findPath(body[0], body.at(-1), new Set(body.slice(1, -1))) !== null
  }

  safestNeighbor() {
    const occupied = new Set(this.body.slice(0, -1))
    let best = null
    let mostRoom = -1
    for (const next of neighbors(this.body[0])) {
      if (occupied.has(next)) continue
      const nextBody = [next, ...this.body.slice(0, -1)]
      const room = reachableCells(next, new Set(nextBody.slice(1, -1)))
      if (room > mostRoom) {
        best = next
        mostRoom = room
      }
    }
    return best
  }

  spawnFood() {
    const empty = []
    const occupied = new Set(this.body)
    for (let cell = 0; cell < CELL_COUNT; cell++) {
      if (!occupied.has(cell)) empty.push(cell)
    }
    this.food = empty.length ? empty[Math.floor(this.random() * empty.length)] : null
  }
}

function findPath(start, goal, blocked) {
  if (start === goal) return []
  const previous = new Int32Array(CELL_COUNT).fill(-2)
  const queue = new Int16Array(CELL_COUNT)
  let read = 0
  let write = 0
  queue[write++] = start
  previous[start] = -1

  while (read < write) {
    const cell = queue[read++]
    for (const next of neighbors(cell)) {
      if (previous[next] !== -2 || (blocked.has(next) && next !== goal)) continue
      previous[next] = cell
      if (next === goal) {
        const path = []
        for (let step = goal; step !== start; step = previous[step]) path.push(step)
        return path.reverse()
      }
      queue[write++] = next
    }
  }
  return null
}

function reachableCells(start, blocked) {
  const seen = new Uint8Array(CELL_COUNT)
  const queue = new Int16Array(CELL_COUNT)
  let read = 0
  let write = 0
  queue[write++] = start
  seen[start] = 1
  while (read < write) {
    for (const next of neighbors(queue[read++])) {
      if (seen[next] || blocked.has(next)) continue
      seen[next] = 1
      queue[write++] = next
    }
  }
  return write
}

function neighbors(cell) {
  const row = Math.floor(cell / SIZE)
  const col = cell % SIZE
  const result = []
  for (const [dCol, dRow] of DIRECTIONS) {
    const nextCol = col + dCol
    const nextRow = row + dRow
    if (nextCol >= 0 && nextCol < SIZE && nextRow >= 0 && nextRow < SIZE) {
      result.push(nextRow * SIZE + nextCol)
    }
  }
  return result
}
