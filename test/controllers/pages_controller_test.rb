require "test_helper"

class PagesControllerTest < ActionDispatch::IntegrationTest
  test "home renders the hero" do
    get root_path

    assert_response :success
    assert_select "h1#hero-title img[alt=Rival]"
    assert_select ".hero__tagline", text: "Teach a computer to play games."
    assert_select "a.btn--primary", text: /Start building/
  end

  test "signed-in people are sent from the landing page to their projects" do
    sign_in_as
    get root_path

    assert_redirected_to projects_path
  end

  test "hero deck renders one tab and panel per card with exactly one selected" do
    get root_path

    cards = PagesHelper::HERO_CARDS
    assert_select "[role=tablist][aria-label=Games]" do
      assert_select "[role=tab]", count: cards.size
      assert_select "[role=tab][aria-selected=true][tabindex='0']", count: 1
      assert_select "[role=tab][aria-selected=false][tabindex='-1']", count: cards.size - 1
    end
    assert_select "[role=tabpanel]", count: cards.size
    assert_select "[role=tabpanel]:not([hidden])", count: 1

    cards.each do |card|
      assert_select "#hero-deck-tab-#{card.key}[aria-controls=hero-deck-panel-#{card.key}]"
      assert_select "#hero-deck-panel-#{card.key}[aria-labelledby=hero-deck-tab-#{card.key}]"
    end
  end

  test "chess card renders the board, engine and controls" do
    get root_path

    assert_select "#hero-deck-panel-chess [data-controller=chess-game][data-chess-game-engine-url-value=?]", ChessHelper::STOCKFISH_URL do
      assert_select "[data-square]", count: 64
      assert_select "[data-square][tabindex='0']", count: 1
      assert_select ".chess__square .chess__piece:not([data-piece=''])", count: 32
      assert_select "input[type=radio][name=chess-game-difficulty]", count: 5
      assert_select "input[type=radio][name=chess-game-difficulty][checked]", count: 1
      assert_select "[aria-live=polite]"
    end
  end

  test "connect 4 card renders the board and controls" do
    get root_path

    assert_select "#hero-deck-panel-connect-4 [data-controller=connect-four-game]" do
      assert_select "[data-connect-four-game-target=cell]", count: ConnectFourHelper::COLUMNS * ConnectFourHelper::ROWS
      assert_select "[data-connect-four-game-target=column]", count: ConnectFourHelper::COLUMNS
      assert_select "[data-connect-four-game-target=column][tabindex='0']", count: 1
      assert_select "input[type=radio][name=connect-four-game-difficulty]", count: 5
      assert_select "[data-connect-four-game-target=undo][disabled]"
      assert_select "[aria-live=polite]"
    end
  end

  test "2048 card renders the board and its own controls" do
    get root_path

    assert_select "#hero-deck-panel-2048 [data-controller=game-2048]" do
      assert_select ".t2048__slot", count: 16
      assert_select "[data-game-2048-target=board][role=img]"
      assert_select "[data-game-2048-target=overlay][hidden] button", text: "Play again"
      assert_select "input[type=radio][name=game-2048-speed]", count: 4
      assert_select "[data-game-2048-target=pause]", text: "Pause"
      assert_select "button", text: "Restart"
      assert_select "[data-game-2048-target=score]"
      # Not a versus game: no difficulty or Undo.
      assert_select "input[name$=difficulty]", count: 0
      assert_select "button", text: "Undo", count: 0
    end
  end

  test "wordle card renders the board, word form and word list URL" do
    get root_path

    assert_select "#hero-deck-panel-wordle [data-controller=wordle-game]" do |card|
      assert_match %r{\A/assets/wordle_words-\h+\.txt\z}, card.first["data-wordle-game-words-url-value"]
      assert_select "[data-wordle-game-target=row]", count: WordleHelper::MAX_GUESSES
      assert_select "[data-wordle-game-target=row] .wordle__tile", count: WordleHelper::MAX_GUESSES * WordleHelper::WORD_LENGTH
      assert_select "form[novalidate] input#wordle-secret[maxlength='5'][autocomplete=off]"
      assert_select "label[for=wordle-secret]"
      assert_select "button[type=submit]", text: "Let the bot guess"
    end
  end

  test "snake card renders its 8 by 8 board and controls" do
    get root_path

    assert_select "#hero-deck-panel-snake [data-controller=snake-game]" do
      assert_select "[data-snake-game-target=cells] .snake__cell", count: 64
      assert_select "input[type=radio][name=snake-game-speed]", count: 4
      assert_select "[data-snake-game-target=modeButton]", text: "Play myself"
      assert_select "[data-snake-game-target=dpad][hidden]"
      assert_select "[data-direction=up][aria-label='Move up']"
      assert_select "[data-direction=down][aria-label='Move down']"
    end
  end

  test "how it works lists the three steps in order" do
    get root_path

    assert_select "section#how-it-works[aria-labelledby=how-it-works-title]" do
      assert_select "h2#how-it-works-title", text: "How it works"
      assert_select "ol.steps > li", count: 3
      assert_select ".step__title", text: /Pick a game/
      assert_select ".step__number", text: "03"
      assert_select "img.step__image[loading=lazy][alt]", count: 3
      assert_select ".step__body a", text: "shop"
    end
  end

  test "faq renders an accordion with the first answer open" do
    get root_path

    assert_select "section#faq[aria-labelledby=faq-title]" do
      assert_select "h2#faq-title", text: "Questions"
      assert_select "details.faq-item[name=faq]", count: 5
      assert_select "details.faq-item[open]", count: 1
      assert_select "details.faq-item:first-of-type summary", text: /Who can join\?/
      assert_select ".faq-item__answer a[href='https://hackclub.com/slack']", text: "Hack Club Slack"
    end
  end

  test "footer has the call to action, credits and Hack Club links" do
    get root_path

    assert_select "footer.site-footer" do
      assert_select "h2.site-footer__title", text: "Your move."
      assert_select "a.btn", text: /Start playing/
      assert_select "img.site-footer__art[alt=''][loading=lazy]"
      assert_select ".site-footer__about a[href='https://hackclub.com']", text: "Hack Club"
      assert_select "nav[aria-label='Hack Club'] a.site-footer__link", count: ApplicationHelper::FOOTER_LINKS.size
    end
  end

  test "snake appears alongside Wordle in the game deck" do
    get root_path

    assert_select "#hero-deck-tab-wordle", count: 1
    assert_select "#hero-deck-panel-wordle", count: 1
    assert_select "#hero-deck-tab-snake", count: 1
    assert_select "#hero-deck-panel-snake", count: 1
  end

  test "game cards share the layout" do
    get root_path

    assert_select ".game-card", count: 5
    [ "Chess", "Connect 4", "2048", "Wordle", "Snake" ].each { |title| assert_select ".game-card__title", text: title }
    assert_select ".game-card input[name$=difficulty]", count: 10 # Chess and Connect 4
  end

  test "the Stockfish engine is served from public/" do
    assert File.exist?(Rails.public_path.join(ChessHelper::STOCKFISH_URL.delete_prefix("/")))
    assert File.exist?(Rails.public_path.join(ChessHelper::STOCKFISH_URL.delete_prefix("/").sub(/\.js\z/, ".wasm")))
  end

  test "card keys must be safe for element ids" do
    assert_raises(ArgumentError) { CardDeckHelper::Card.new(key: "bad key\"", label: "Bad") }
  end

  test "the shop belt shows available items, looped, with the copy hidden from screen readers" do
    ShopItem.create!(name: "Pi", description: "A computer.", price: 40, category: "hardware")
    ShopItem.create!(name: "Secret", description: "Hidden.", price: 1, category: "swag", available: false)

    get root_path

    assert_select "#how-it-works + #shop" do
      assert_select ".shop-preview__lap", count: 2
      assert_select ".shop-preview__lap:not([aria-hidden]) .shop-preview__card", count: ShopHelper::CAROUSEL_MIN_CARDS
      assert_select ".shop-preview__lap[aria-hidden=true]", count: 1
      assert_select ".shop-preview__name", text: "Pi", minimum: 1
      assert_select ".shop-preview__name", text: "Secret", count: 0
    end
  end

  test "no shop section while the shop is empty" do
    get root_path
    assert_select "#shop", count: 0
  end

  test "every page uses the Rival favicon, not the Rails default icons" do
    get root_path

    assert_select "link[rel=icon][type='image/png'][href^='/assets/favicon-']", count: 1
    assert_select "link[rel=apple-touch-icon][href^='/assets/favicon-']", count: 1
    assert_select "link[href='/icon.png'], link[href='/icon.svg']", count: 0
  end
end
