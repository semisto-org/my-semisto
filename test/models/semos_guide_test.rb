require "test_helper"

# Le guide des Semos (epic #826, D32, ISC-1602) : dix chapitres dont les valeurs
# viennent de la règle en vigueur, un journal tiré de l'historique des règles,
# et aucune promesse que le système ne tient pas encore.
class SemosGuideTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @policy = @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 1, 1)))
    @guide = SemosGuide.new(@policy)
  end

  def all_text(guide = @guide)
    guide.chapters.flat_map { |c| [ c.title, c.summary, *c.paragraphs.map(&:text) ] } +
      guide.questions.flat_map { |q| [ q.question, q.answer ] }
  end

  test "dix chapitres numérotés, aucune valeur oubliée" do
    assert_equal SemosGuide::CHAPTERS, @guide.chapters.map(&:key)
    assert_equal (1..10).to_a, @guide.chapters.map(&:number)
    leftovers = all_text.grep(/%\{|%<|translation missing/i)
    assert_empty leftovers
    assert @guide.questions.size >= 5
  end

  test "les valeurs viennent de la règle : changer la fonte change le guide" do
    assert all_text.any? { |t| t.include?(Semos.percent(300)) }
    @policy.demurrage_rate_bp = 200
    other = SemosGuide.new(@policy)
    fonte = other.chapter_for("demurrage")
    assert_equal "Chaque mois, un solde positif perd #{Semos.percent(200)}.", fonte.summary
    assert_includes fonte.paragraphs.first.text, "environ #{Semos.percent(2_200)}"
    assert_includes @guide.chapter_for("demurrage").paragraphs.first.text, "environ #{Semos.percent(3_100)}"
  end

  test "la fonte est calculée, pas recopiée" do
    assert_equal 30, @guide.next_demurrage_cents(1_000)
    assert_equal 0, @guide.next_demurrage_cents(0)
    assert_equal 0, @guide.next_demurrage_cents(-500)
    assert_equal Semos.amount(970), @guide.values[:example_month]
  end

  test "tant qu'un mécanisme n'est pas livré, son paragraphe le dit" do
    nothing_live = SemosGuide::LIVE.transform_values { false }
    soon = SemosGuide.new(@policy, live: nothing_live).chapters.flat_map(&:paragraphs).filter_map(&:soon).uniq
    assert_includes soon, :emission
    assert_includes soon, :demurrage
    assert_includes soon, :control
    assert (soon - SemosGuide::LIVE.keys).empty?, "chaque marque « soon » correspond à un interrupteur LIVE"
  end

  test "l'émission nocturne est en service : plus de marque sur ses paragraphes" do
    assert SemosGuide::LIVE[:emission]
    soon = @guide.chapters.flat_map(&:paragraphs).filter_map(&:soon)
    refute_includes soon, :emission
    gagner = @guide.chapter_for("earn").paragraphs.map(&:text).join(" ")
    assert_includes gagner, "depuis l'ouverture des Semos, le 1er janvier 2026"
  end

  test "la part client est en service et le pilotage dit ce que compte le pot commun" do
    refute_includes @guide.chapters.flat_map(&:paragraphs).filter_map(&:soon), :client_share
    SemosAccount.ensure_for!(@hub)
    Semos::Ledger.post!(debit: SemosAccount.system!(@hub, :emission), credit: SemosAccount.system!(@hub, :community_pot),
                        amount_cents: 750, kind: "invoice_fee", occurred_on: Date.current)
    pilotage = SemosGuide.new(@policy).chapter_for("governance").paragraphs.map(&:text).join(" ")
    assert_includes pilotage, "Il compte aujourd'hui 7,5 Semos"
  end

  test "voisins : précédent et suivant" do
    assert_equal [ nil, "earn" ], @guide.neighbours("why")
    assert_equal %w[demurrage charter], @guide.neighbours("overdraft")
    assert_equal [ "journal", nil ], @guide.neighbours("faq")
    assert_nil @guide.chapter_for("inconnu")
    refute SemosGuide.chapter?("inconnu")
  end

  test "le journal : l'ouverture, puis chaque valeur qui change, la plus récente d'abord" do
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.current + 30, demurrage_rate_bp: 200))
    journal = @guide.journal
    first = journal.first
    assert first.upcoming
    assert_equal 1, first.lines.size
    assert_includes first.lines.first, Semos.percent(300)
    assert_includes first.lines.first, Semos.percent(200)
    opening = journal.find { |e| e.date == Date.new(2026, 1, 1) }
    refute opening.upcoming
    assert_includes opening.lines.first, Semos.percent(300)
    assert journal.any? { |e| e.date == SemosCharter::PUBLISHED_ON[1] }
    assert_equal journal.map(&:date).sort.reverse, journal.map(&:date)
  end

  test "chercher : sans accents ni casse, jusque dans la charte et la FAQ" do
    assert_includes @guide.search("FONTE").map(&:key), "demurrage"
    assert_includes @guide.search("decouvert").map(&:key), "overdraft"
    assert_includes @guide.search("registre").map(&:key), "ledger"
    # un mot de la charte seulement (article 11)
    assert_includes @guide.search("gelé").map(&:key), "charter"
    assert_empty @guide.search("  ")
    assert_empty @guide.search("zzzintrouvable")
  end
end
