require "test_helper"

# T10 Réunions (ISC-834) — LA PAGE DU TYPE, au modèle.
#
# Ce que ce banc prouve, et qui est tout le sujet de la sous-feature :
#   • les éditions sont bornées à ce que CE lecteur peut voir — les éditions
#     vivent dans des projets différents du hub, et une page qui listerait
#     celles d'un projet fermé serait une porte dérobée ;
#   • le taux de complétion par édition se calcule sur le MÊME état d'action
#     que « La dernière fois » (soldée = réglée en séance OU to-do terminé) ;
#   • les décisions sont EXTRAITES du compte rendu, jamais résumées ni
#     inventées : sans section « Décisions », une édition n'apporte rien.
class MeetingTypeLedgerTest < ActiveSupport::TestCase
  setup do
    @organizer = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    @type = @hub.meeting_types.create!(name: "Semisto Day", description: "un par trimestre")
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @organizer,
                               access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @organizer).root_recording
  end

  def edit!(title, at_time, projet: @project, calendrier: @schedule, type: @type)
    recording = Recording.compose!(bucket: projet, creator: @organizer, parent: calendrier,
                                   recordable: ScheduleEntry.new(starts_at: at_time, meeting_type: type),
                                   title: title)
    recording.recordable
  end

  def action!(entry, body, owner: nil) = entry.meeting_actions.create!(body: body, created_by: @organizer, owner: owner)

  def ledger(viewer = @organizer) = MeetingTypeLedger.for(type: @type, viewer: viewer)

  # ── Les éditions ────────────────────────────────────────────────────────────

  test "les éditions sont listées de la plus récente à la plus ancienne" do
    june = edit!("Semisto Day — été", 90.days.ago)
    september = edit!("Semisto Day — automne", 2.days.ago)
    december = edit!("Semisto Day — hiver", 60.days.from_now)

    assert_equal [ december.id, september.id, june.id ], ledger.editions.map { |e| e.entry.id }
  end

  test "une édition d'un projet fermé n'apparaît pas pour qui n'y a pas accès" do
    open = edit!("Semisto Day — ouvert", 10.days.ago)
    closed = Project.create!(hub: @hub, name: "Bureau", kind: "circle", creator: @organizer, access: "invite_only")
    calendar = closed.install_tool!(kind: "schedule", name: "Agenda", creator: @organizer).root_recording
    hidden = edit!("Semisto Day — fermé", 5.days.ago, projet: closed, calendrier: calendar)

    assert_equal [ hidden.id, open.id ], ledger(@organizer).editions.map { |e| e.entry.id },
      "le créateur du projet fermé voit les deux"
    assert_equal [ open.id ], ledger(@other_one).editions.map { |e| e.entry.id },
      "un membre du hub sans accès au projet fermé ne voit que l'édition ouverte"
  end

  test "une édition à la corbeille sort de la liste" do
    kept = edit!("Semisto Day — été", 30.days.ago)
    discarded = edit!("Semisto Day — brouillon", 20.days.ago)
    discarded.recording.trash!

    assert_equal [ kept.id ], ledger.editions.map { |e| e.entry.id }
  end

  # ── Le taux de complétion ───────────────────────────────────────────────────

  test "le taux par édition compte les actions soldées, pas les to-dos promus" do
    june = edit!("Semisto Day — été", 30.days.ago)
    settled = action!(june, "Recompter la caisse")
    settled.settle!
    action!(june, "Signer le devis")
    action!(june, "Écrire le protocole")

    edition = ledger.editions.first
    assert_equal 3, edition.total
    assert_equal 1, edition.settled
    assert_equal 2, edition.outstanding
    assert_equal 33, edition.percent
    assert_not edition.complete?
  end

  test "une édition sans action se dit sans action, et ne prétend pas être complète" do
    edit!("Semisto Day — été", 30.days.ago)
    edition = ledger.editions.first

    assert_not edition.actions?
    assert_equal 0, edition.percent
    assert_not edition.complete?, "zéro action sur zéro n'est pas « tout est fait »"
  end

  test "le cumul de l'en-tête additionne toutes les éditions visibles" do
    june = edit!("Semisto Day — été", 60.days.ago)
    september = edit!("Semisto Day — automne", 10.days.ago)
    action!(june, "A").settle!
    action!(june, "B")
    action!(september, "C").settle!

    assert_equal 3, ledger.total_actions
    assert_equal 2, ledger.settled_actions
  end

  # ── Le registre des décisions ───────────────────────────────────────────────

  def cr!(entry, html)
    entry.update!(minutes: html)
    entry
  end

  test "les décisions sont extraites de la section « Décisions », telles quelles" do
    june = edit!("Semisto Day — été", 30.days.ago)
    cr!(june, <<~HTML)
      <h2>L'essentiel</h2>
      <ul><li>Le cursus tient sa promesse.</li></ul>
      <h2>Décisions</h2>
      <ul>
        <li>Un second devis d'irrigation sera demandé avant toute signature.</li>
        <li>La vieille serre est conservée comme abri de rempotage.</li>
      </ul>
      <h2>Par sujet</h2>
      <p>Bilan du cursus — Maëlle</p>
    HTML

    edition = ledger.editions.first
    assert_equal [ "Un second devis d'irrigation sera demandé avant toute signature.",
                   "La vieille serre est conservée comme abri de rempotage." ], edition.decisions
    assert_equal 1, ledger.decisions_register.size
    assert_equal 2, ledger.decisions_count
  end

  test "un titre de section qui varie est reconnu ; « Par sujet » n'entre jamais dans le registre" do
    june = edit!("Semisto Day — été", 30.days.ago)
    cr!(june, "<h3>Nos décisions prises</h3><ul><li>On garde la serre.</li></ul><h3>Par sujet</h3><ul><li>Pas une décision.</li></ul>")

    assert_equal [ "On garde la serre." ], ledger.editions.first.decisions
  end

  test "« Aucune décision formelle » ne remplit pas le registre" do
    june = edit!("Semisto Day — été", 30.days.ago)
    cr!(june, "<h2>Décisions</h2><p>Aucune décision formelle.</p>")

    assert_empty ledger.editions.first.decisions
    assert_not ledger.decisions?, "un registre de non-décisions ne vaut rien"
  end

  test "sans compte rendu, ou sans section Décisions, aucune décision n'est inventée" do
    without_cr = edit!("Semisto Day — été", 30.days.ago)
    other = edit!("Semisto Day — automne", 10.days.ago)
    cr!(other, "<h2>L'essentiel</h2><ul><li>Trois chiffres.</li></ul>")

    assert(ledger.editions.all? { |e| e.decisions.empty? })
    assert_not ledger.decisions?
    assert_equal 0, ledger.decisions_count
    assert without_cr.persisted?
  end

  test "le registre garde l'ordre des éditions — la plus récente d'abord" do
    june = edit!("Semisto Day — été", 60.days.ago)
    september = edit!("Semisto Day — automne", 10.days.ago)
    cr!(june, "<h2>Décisions</h2><ul><li>Décision de juin.</li></ul>")
    cr!(september, "<h2>Décisions</h2><ul><li>Décision de septembre.</li></ul>")

    assert_equal [ "Décision de septembre.", "Décision de juin." ],
      ledger.decisions_register.flat_map(&:decisions)
  end

  test "les décisions consignées en séance entrent au registre, avant celles du compte rendu, sans doublon" do
    june = edit!("Semisto Day — été", 30.days.ago)
    june.meeting_decisions.create!(subject: "Serre", outcome: "On garde la serre.", created_by: @organizer)
    cr!(june, "<h2>Décisions</h2><ul><li>Serre : on garde la serre.</li><li>Un second devis sera demandé.</li></ul>")

    assert_equal [ "Serre : On garde la serre.", "Un second devis sera demandé." ], ledger.editions.first.decisions
    assert_equal 2, ledger.decisions_count
  end

  test "une décision consignée suffit, même sans compte rendu" do
    june = edit!("Semisto Day — été", 30.days.ago)
    june.meeting_decisions.create!(subject: "Budget plants validé", created_by: @organizer)

    assert_equal [ "Budget plants validé" ], ledger.editions.first.decisions
    assert ledger.decisions?
  end
end
