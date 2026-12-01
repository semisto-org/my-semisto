require "test_helper"

# T10 Réunions (ISC-826) — CE QUE LE RAPPEL J-5 EMBARQUE, au modèle.
#
# Ce que ce banc prouve :
#   • le brief n'existe que là où il a quelque chose à préparer — réunion TYPÉE
#     et pas encore commencée ; ailleurs il se tait (nil), et le rappel reste
#     ce qu'il était ;
#   • les deux comptes qu'il porte sont ceux de « La dernière fois » (même
#     calcul, `MeetingRecap`) et de l'ordre du jour du jour même ;
#   • ils sont DÉRIVÉS : solder une action change le brief sans qu'on retouche
#     la notification — c'est toute la raison de ne rien y copier.
class MeetingReminderBriefTest < ActiveSupport::TestCase
  setup do
    @orga = users(:one)
    @hub = hubs(:wallonie)
    @type = @hub.meeting_types.create!(name: "Semisto Day")
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @orga,
                               access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @orga).root_recording
    @juin = editer!("Semisto Day — été", 90.days.ago)
    @septembre = editer!("Semisto Day — automne", 5.days.from_now)
  end

  def editer!(titre, quand, type: @type)
    recording = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
                                   recordable: ScheduleEntry.new(starts_at: quand, meeting_type: type),
                                   title: titre)
    entry = recording.recordable
    entry.designate_organizers!([ @orga.id ])
    entry
  end

  def brief(entry = @septembre) = MeetingReminderBrief.for(entry: entry, viewer: @orga)

  # ── Quand le brief se tait ──────────────────────────────────────────────────

  test "sans type de réunion, pas de brief — l'événement n'a pas d'édition précédente à rappeler" do
    ordinaire = editer!("Chantier participatif", 4.days.from_now, type: nil)
    assert_nil MeetingReminderBrief.for(entry: ordinaire, viewer: @orga)
  end

  test "réunion déjà démarrée : plus rien à préparer" do
    @septembre.start_meeting!(@orga)
    assert_nil brief, "un brief de préparation sur une réunion en cours n'a plus d'objet"
  end

  # ── Les deux comptes ────────────────────────────────────────────────────────

  test "le brief compte les points de l'ordre du jour et ce qui est resté ouvert la dernière fois" do
    @septembre.agenda_items.create!(kind: "point", title: "Météo", position: 1)
    @septembre.agenda_items.create!(kind: "pause", title: "Déjeuner", position: 2)
    reglee = @juin.meeting_actions.create!(body: "Recompter la caisse", created_by: @orga)
    reglee.settle!
    @juin.meeting_actions.create!(body: "Signer le devis", created_by: @orga)
    @juin.meeting_actions.create!(body: "Écrire le protocole", created_by: @orga)

    assert_equal 2, brief.agenda_count
    assert_equal 2, brief.outstanding_count
    assert_equal "prete", brief.message_key
  end

  test "ordre du jour vide : le brief le NOMME plutôt que de se taire" do
    @juin.meeting_actions.create!(body: "Signer le devis", created_by: @orga)

    assert_equal 0, brief.agenda_count
    assert_equal 1, brief.outstanding_count
    assert_equal "a_preparer_avec_restes", brief.message_key
  end

  test "sans édition précédente ET sans ordre du jour, le brief appelle à poser l'ordre du jour" do
    neuve = editer!("Comité neuf", 4.days.from_now, type: @hub.meeting_types.create!(name: "Comité"))
    b = MeetingReminderBrief.for(entry: neuve, viewer: @orga)

    assert_equal 0, b.outstanding_count, "pas d'édition précédente = rien d'ouvert"
    assert_equal "a_preparer", b.message_key
  end

  test "tout soldé la dernière fois : le brief le dit, il ne compte pas à zéro" do
    @septembre.agenda_items.create!(kind: "point", title: "Météo", position: 1)
    @juin.meeting_actions.create!(body: "Recompter la caisse", created_by: @orga).settle!

    assert_equal "prete_sans_restes", brief.message_key
  end

  # ── Dérivé, jamais figé ─────────────────────────────────────────────────────

  test "solder une action change le brief sans qu'on touche à la notification" do
    action = @juin.meeting_actions.create!(body: "Signer le devis", created_by: @orga)
    assert_equal 1, brief.outstanding_count

    action.settle!
    assert_equal 0, brief.outstanding_count, "le brief est recalculé, jamais recopié"
  end
end
