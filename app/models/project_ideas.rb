# Starter ideas for the new-project popup ("Need an idea?"), by game, the
# easiest first. A game's button fills in its ideas in turn; shuffle picks any.
# They only fill the fields, so people can make them their own. Edit freely.
module ProjectIdeas
  GAMES = {
    "Wordle" => [
      { name: "Wordle Whisperer",
        description: "A bot that solves Wordle in as few guesses as it can, by always picking the word that rules out the most answers." },
      { name: "Vowel Goblin",
        description: "A Wordle bot that opens with every vowel it can cram in, then narrows things down from there. Surprisingly decent." },
      { name: "Lucky Guess",
        description: "A Wordle bot that guesses any word that could still be right. Dumb, fast, and better than you'd think." }
    ],
    "Connect Four" => [
      { name: "Center Hog",
        description: "A Connect Four bot that grabs the middle column whenever it can and dares you to stop it." },
      { name: "Gravity Well",
        description: "A Connect Four bot that looks a few moves ahead with minimax and never misses a block." },
      { name: "Drop Bear",
        description: "A Connect Four bot that plays each move against itself a thousand times and picks whichever wins most." }
    ],
    "2048" => [
      { name: "Corner Camper",
        description: "A 2048 bot that keeps its biggest tile wedged in one corner and never, ever lets it go." },
      { name: "Tile Hoarder",
        description: "A 2048 bot that looks a few swipes ahead and picks the move that leaves the board emptiest." },
      { name: "Swipe Right",
        description: "A 2048 bot that plays thousands of random games from each move and goes with the one that does best." }
    ],
    "Chess" => [
      { name: "Knight Rider",
        description: "A chess bot that only moves knights. It loses a lot." },
      { name: "Blunder Buddy",
        description: "A chess bot that plays whatever looks best right now, with no look-ahead. Great to beat, fun to improve." },
      { name: "Pawn Star",
        description: "A chess bot that counts material, looks three moves ahead, and trades pieces whenever it's winning." }
    ]
  }.freeze
end
