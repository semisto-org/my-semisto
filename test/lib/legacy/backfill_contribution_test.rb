require "test_helper"

# #388 — le script de backfill des contributions legacy. On l'exécute pour de vrai
# sur des recettes fabriquées ici : d'abord en DRY-RUN (il ne doit RIEN écrire),
# puis en APPLY, puis une seconde fois pour prouver l'idempotence.
class BackfillContributionTest < ActiveSupport::TestCase
  SCRIPT = Rails.root.join("script/backfill_legacy_contribution.rb")

  setup do
    @hub = hubs(:wallonie)
    # Recette legacy avec marqueur de contribution dans les notes (ce que pose
    # `RevenueImporter#composed_notes`). HT 100 € à 6 % → TTC 106 €.
    @with_marker = create_revenue("Formation legacy", "Contribution Semisto (legacy) : 12.50 €")
    LegacyRef.link!("revenues", 1, @with_marker)

    # Recette legacy SANS marqueur : jamais touchée.
    @without_marker = create_revenue("Vente legacy", "Aucune contribution ici")
    LegacyRef.link!("revenues", 2, @without_marker)

    # Recette du nouveau Terranova (pas de LegacyRef) portant pourtant le texte :
    # le script ne doit pas la considérer.
    @native = create_revenue("Saisie native", "Contribution Semisto (legacy) : 99.00 €")
  end

  def create_revenue(name, notes)
    @hub.revenues.create!(name: name, amount_excl_vat_euros: "100", vat_rate: "6",
                          status: "received", notes: notes)
  end

  def run_script(apply: false)
    original = ENV["APPLY"]
    ENV["APPLY"] = apply ? "1" : nil
    capture_io { load SCRIPT.to_s }
  ensure
    ENV["APPLY"] = original
  end

  test "le dry-run n'écrit rien mais annonce ce qu'il ferait" do
    out, = run_script(apply: false)
    assert_match(/DRY-RUN/, out)
    assert_match(/PLAN.*Formation legacy/, out)
    assert_equal 0, @with_marker.reload.contribution_cents
  end

  test "APPLY pose la contribution, et seulement sur les recettes legacy marquées" do
    run_script(apply: true)
    assert_equal 1_250, @with_marker.reload.contribution_cents
    assert_equal 0, @without_marker.reload.contribution_cents
    assert_equal 0, @native.reload.contribution_cents
  end

  test "relancer le script est idempotent (pas de double comptage)" do
    run_script(apply: true)
    out, = run_script(apply: true)
    assert_match(/SKIP.*Formation legacy/, out)
    assert_equal 1_250, @with_marker.reload.contribution_cents
  end

  test "une contribution legacy supérieure au TTC est signalée, pas forcée" do
    over = create_revenue("Incohérente", "Contribution Semisto (legacy) : 500.00 €")
    LegacyRef.link!("revenues", 3, over)
    out, = run_script(apply: true)
    assert_match(/WARN.*Incohérente/, out)
    assert_equal 0, over.reload.contribution_cents
  end
end
