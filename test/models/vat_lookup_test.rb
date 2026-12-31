require "test_helper"

# 2026-10-28 — un n° de TVA remplit la fiche contact : nom et adresse du siège
# (VIES), présence sur Peppol (Recommand). Sans réseau : les transports rendent
# ce que les API rendraient.
class VatLookupTest < ActiveSupport::TestCase
  def lives_returning(payloads)
    queue = payloads.is_a?(Array) ? payloads.dup : [ payloads ]
    calls = []
    http = lambda do |uri|
      calls << uri.path
      [ 200, JSON.generate(queue.size > 1 ? queue.shift : queue.first) ]
    end
    [ ClientLives.new(http: http, pause: 0), calls ]
  end

  SEMISTO = { "isValid" => true, "userError" => "VALID", "name" => "ASBL Semisto",
              "address" => "Fonds d' Ahinvaux 1\n5530 Yvoir" }.freeze

  test "VIES rend le nom et l'adresse du siège, découpée en rue, code postal et ville" do
    lives, calls = lives_returning(SEMISTO)
    result = lives.lookup("be 0790.631.657")

    assert_equal [ "/taxation_customs/vies/rest-api/ms/BE/vat/0790631657" ], calls
    assert result.valid
    assert_equal "ASBL Semisto", result.name
    assert_equal "Fonds d' Ahinvaux 1", result.street
    assert_equal "5530", result.postal_code
    assert_equal "Yvoir", result.city
    assert_equal "BE", result.country
  end

  test "les adresses étrangères se découpent aussi (code postal néerlandais, adresse sur trois lignes)" do
    assert_equal [ "11 RUE AMPERE", "26600", "PONT DE L ISERE" ], ClientLives.split_address("11 RUE AMPERE\n26600 PONT DE L ISERE", "FR")
    assert_equal [ "Keizersgracht 1", "1015 CJ", "AMSTERDAM" ], ClientLives.split_address("Keizersgracht 1\n1015 CJ AMSTERDAM", "NL")
    assert_equal [ "Rue Haute 3, Bâtiment B", "1000", "Bruxelles" ], ClientLives.split_address("Rue Haute 3\nBâtiment B\n1000 Bruxelles", "BE")
    assert_equal [ "Adresse inconnue", nil, nil ], ClientLives.split_address("Adresse inconnue", "BE")
    assert_equal [ nil, nil, nil ], ClientLives.split_address("---", "BE")
  end

  test "un État membre saturé : on réessaie une fois, puis on rend nil (rien n'est inventé)" do
    busy = { "isValid" => false, "userError" => "MS_MAX_CONCURRENT_REQ", "name" => "---", "address" => "---" }
    lives, calls = lives_returning([ busy, SEMISTO ])
    assert_equal "ASBL Semisto", lives.lookup("BE0790631657").name
    assert_equal 2, calls.size

    lives, calls = lives_returning(busy)
    assert_nil lives.lookup("BE0790631657")
    assert_equal 2, calls.size

    assert_nil ClientLives.new(http: ->(_uri) { [ 503, "" ] }, pause: 0).lookup("BE0790631657")
  end

  test "un numéro inexistant dans VIES ou mal formé" do
    lives, = lives_returning({ "isValid" => false, "userError" => "INVALID", "name" => "---", "address" => "---" })
    assert_equal false, lives.lookup("BE0790631657").valid

    lives, calls = lives_returning(SEMISTO)
    assert_nil lives.lookup("BE0790631658") # clé modulo 97 fausse : on ne demande même pas
    assert_empty calls
  end

  test "la recherche dit si l'entreprise est sur Peppol, 0208 puis 9925, et rien quand Recommand manque" do
    lives, = lives_returning(SEMISTO)
    verified = []
    recommand = Object.new
    recommand.define_singleton_method(:verify_recipient) do |address|
      verified << address
      { "isValid" => address.start_with?("9925:") }
    end

    data = VatLookup.call("BE0790631657", lives: lives, recommand: recommand)
    assert_equal true, data[:found]
    assert_equal "Fonds d' Ahinvaux 1", data[:street]
    assert_equal true, data[:peppol]
    assert_equal "9925:BE0790631657", data[:peppol_address]
    assert_equal [ "0208:0790631657", "9925:BE0790631657" ], verified

    recommand.define_singleton_method(:verify_recipient) { |_address| { "isValid" => false } }
    assert_equal false, VatLookup.call("BE0790631657", lives: lives, recommand: recommand)[:peppol]

    recommand.define_singleton_method(:verify_recipient) { |_address| raise RecommandClient::Error, "Recommand a répondu 500" }
    assert_nil VatLookup.call("BE0790631657", lives: lives, recommand: recommand)[:peppol]

    assert_nil VatLookup.call("BE0790631657", lives: lives)[:peppol] # clés absentes sous test
    assert_nil VatLookup.call("12", lives: lives)
  end
end
