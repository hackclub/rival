module PagesHelper
  # Cards in the home page hero deck. To give a game real content, create a
  # partial (e.g. "pages/home/cards/chess") and pass it as `partial:`.
  HERO_CARDS = [
    CardDeckHelper::Card.new(key: "chess", label: "Chess", icon: "home/chess-logo.svg", partial: "pages/home/cards/chess"),
    CardDeckHelper::Card.new(key: "connect-4", label: "Connect 4", icon: "home/connect-4-logo.svg", partial: "pages/home/cards/connect_four"),
    CardDeckHelper::Card.new(key: "2048", label: "2048", icon: "home/2048-logo.svg", partial: "pages/home/cards/game_2048"),
    CardDeckHelper::Card.new(key: "wordle", label: "Wordle", icon: "home/wordle-logo.svg", partial: "pages/home/cards/wordle"),
    CardDeckHelper::Card.new(key: "snake", label: "Snake", icon: "home/snake-logo.svg", partial: "pages/home/cards/snake"),
    CardDeckHelper::Card.new(key: "more", label: "More games", glyph: "+", label_hidden: true)
  ].freeze

  def hero_cards = HERO_CARDS

  # "How it works" steps. `body` may contain links (it's HTML-safe); the
  # images already include their own black frame.
  def how_it_works_steps
    [
      { title: "Pick a game", image: "home/pick-a-game.png", size: [ 774, 478 ],
        alt: "A chess position from a game in progress",
        body: "You can choose literally any type of game (or even make your own)!" },
      { title: "Code a bot", image: "home/code-a-bot.png", size: [ 846, 474 ],
        alt: "A short Python function that picks the highest-scoring legal move",
        body: "Beginners are welcome and encouraged! You can start with easier games." },
      { title: "Get prizes", image: "home/get-prizes.png", size: [ 792, 474 ],
        alt: "Prizes: a laptop, an iPad, a Raspberry Pi and Cloudflare credits",
        body: safe_join([ "You can get laptops, iPads, Raspberry Pis, grant cards, etc. from the ",
                          link_to("shop", shop_url), "!" ]) }
    ]
  end

  HACK_CLUB_SLACK_URL = "https://hackclub.com/slack".freeze

  # FAQ entries. Answers are HTML-safe so they can contain links.
  def faqs
    [
      { question: "Who can join?",
        answer: "Anyone 18 or under, anywhere in the world. It's free." },
      { question: "I'm a total beginner. Can I still do this?",
        answer: "Yes! You can start with a super simple game like Tic-Tac-Toe." },
      { question: "What type of games are allowed?",
        answer: "Any game that can be played using a bot. You can even invent your own!" },
      { question: "What do I get?",
        answer: safe_join([ "You can choose anything from the shop and we'll ship it!" ]) },
      { question: "Where do I get help?",
        answer: safe_join([ "Ask in the ", link_to("Hack Club Slack", HACK_CLUB_SLACK_URL, target: "_blank", rel: "noopener"),
                            ". Someone there has hit your error before." ]) }
    ]
  end
end
