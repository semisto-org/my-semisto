require "test_helper"

# ISC-811 (T2 Réunions) — l'ordre du jour au MODÈLE : kinds, validations D10
# (une pause n'a jamais de porteur), porteur recevable (#876 : humain du hub),
# et surtout LA GARDE D2 — l'écriture réservée aux organisateurs, imposée ici
# et pas au contrôleur, pour que ni l'API ni la console d'un écran tiers ne la
# contournent.
class AgendaItemTest < ActiveSupport::TestCase
  setup do
    @organizer = users(:one)
    @lecteur = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @organizer)
    [ @organizer, @lecteur ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @organizer).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 7.days.from_now.change(hour: 9, min: 30),
                                    ends_at: 7.days.from_now.change(hour: 16, min: 30)),
      title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @organizer.id ])
  end

  # ── Kinds et validations ────────────────────────────────────────────────────

  test "un point exige un titre, une pause s'en passe et s'affiche « Pause »" do
    Current.user = @organizer
    point = @entry.agenda_items.new(kind: "point")
    assert_not point.valid?
    assert point.errors[:title].any?

    pause = @entry.agenda_items.create!(kind: "pause", duration_minutes: 45)
    assert_equal "Pause", pause.display_title

    named = @entry.agenda_items.create!(kind: "pause", title: "Pause déjeuner")
    assert_equal "Pause déjeuner", named.display_title
  end

  test "un kind inconnu est refusé" do
    Current.user = @organizer
    item = @entry.agenda_items.new(kind: "sieste", title: "?")
    assert_not item.valid?
    assert item.errors[:kind].any?
  end

  test "une pause n'a JAMAIS de porteur (D10)" do
    Current.user = @organizer
    pause = @entry.agenda_items.new(kind: "pause", owner_id: @organizer.id, duration_minutes: 45)
    assert_not pause.valid?
    assert pause.errors[:owner].any?
  end

  test "le porteur d'un point est un humain DU HUB — un id d'ailleurs est refusé au modèle" do
    Current.user = @organizer
    foreign = User.create!(email_address: "ailleurs@example.com", password: "password", full_name: "Ailleurs")
    Membership.create!(user: foreign, hub: hubs(:catalunya), role: "member")

    item = @entry.agenda_items.new(kind: "point", title: "Point forgé", owner_id: foreign.id)
    assert_not item.valid?
    assert item.errors[:owner].any?

    ok = @entry.agenda_items.new(kind: "point", title: "Point porté", owner_id: @lecteur.id)
    assert ok.valid?
  end

  test "la durée est un entier strictement positif, ou rien" do
    Current.user = @organizer
    assert_not @entry.agenda_items.new(kind: "point", title: "A", duration_minutes: 0).valid?
    assert_not @entry.agenda_items.new(kind: "point", title: "A", duration_minutes: -5).valid?
    assert @entry.agenda_items.new(kind: "point", title: "A", duration_minutes: nil).valid?
  end

  # ── La garde D2, au modèle ──────────────────────────────────────────────────

  test "créer, modifier, supprimer : réservés aux organisateurs — l'exception est dédiée" do
    Current.user = @organizer
    item = @entry.agenda_items.create!(kind: "point", title: "Météo et tour d'ouverture", duration_minutes: 15)

    Current.user = @lecteur
    assert_raises(AgendaItem::NotOrganizer) { @entry.agenda_items.create!(kind: "point", title: "Intrusion") }
    assert_raises(AgendaItem::NotOrganizer) { item.update!(title: "Réécrit") }
    assert_raises(AgendaItem::NotOrganizer) { item.destroy! }
    assert AgendaItem.exists?(item.id)
    assert_equal "Météo et tour d'ouverture", item.reload.title
  end

  test "hors requête (Current.user nul : console, import, seed), la garde s'efface" do
    Current.user = nil
    item = @entry.agenda_items.create!(kind: "point", title: "Importé du legacy")
    assert item.persisted?
  end

  test "le réordonnancement passe la garde : un non-organisateur ne bouge rien" do
    Current.user = @organizer
    a = @entry.agenda_items.create!(kind: "point", title: "A", position: 0)
    b = @entry.agenda_items.create!(kind: "point", title: "B", position: 1)

    Current.user = @lecteur
    assert_raises(AgendaItem::NotOrganizer) do
      AgendaItem.reorder!(@entry, [ { id: b.id, position: 0 }, { id: a.id, position: 1 } ])
    end
    assert_equal [ "A", "B" ], @entry.agenda_items.reload.map(&:title)
  end

  test "reorder! réécrit les positions d'un coup et l'ordre reste stable" do
    Current.user = @organizer
    a = @entry.agenda_items.create!(kind: "point", title: "A", position: 0)
    b = @entry.agenda_items.create!(kind: "point", title: "B", position: 1)
    pause = @entry.agenda_items.create!(kind: "pause", position: 2)

    AgendaItem.reorder!(@entry, [ { id: pause.id, position: 0 }, { id: a.id, position: 1 }, { id: b.id, position: 2 } ])
    assert_equal [ pause.id, a.id, b.id ], @entry.agenda_items.reload.map(&:id)
  end

  # ── Le total, recalculé d'office ────────────────────────────────────────────

  test "total, part de pause, durée de l'événement et dépassement" do
    Current.user = @organizer
    @entry.agenda_items.create!(kind: "point", title: "A", duration_minutes: 90)
    @entry.agenda_items.create!(kind: "pause", duration_minutes: 45)
    @entry.agenda_items.create!(kind: "point", title: "B") # non minuté : compte zéro

    assert_equal 135, @entry.agenda_total_minutes
    assert_equal 45, @entry.agenda_pause_minutes
    assert_equal 420, @entry.event_duration_minutes # 9 h 30 → 16 h 30
    assert_not @entry.agenda_overrun?

    @entry.agenda_items.create!(kind: "point", title: "C", duration_minutes: 400)
    assert @entry.reload.agenda_overrun?
  end

  test "sans heure de fin ou en journée entière, pas de « sur » : durée d'événement nulle" do
    @entry.update!(ends_at: nil)
    assert_nil @entry.event_duration_minutes
    @entry.update!(ends_at: @entry.starts_at + 7.hours, all_day: true)
    assert_nil @entry.event_duration_minutes
  end

  # ── « Traité », un état DU POINT (ISC-1060→1063, #1168) ─────────────────────
  # Le cœur de la demande de Michael (2026-09-09) : trois points réglés au café
  # avant la réunion doivent pouvoir se solder SANS qu'on y passe — donc sans
  # que le curseur bouge. Et quand on solde le point courant, le curseur saute
  # au premier point NON TRAITÉ, pas au suivant par position.

  def three_points
    Current.user = @organizer
    a = @entry.agenda_items.create!(kind: "point", title: "Météo", position: 0, duration_minutes: 15)
    b = @entry.agenda_items.create!(kind: "point", title: "Budget", position: 1)
    c = @entry.agenda_items.create!(kind: "point", title: "Divers", position: 2)
    Current.user = nil
    [ a, b, c ]
  end

  test "cover! par un organisateur pose l'horodatage et l'auteur ; uncover! les retire" do
    point, = three_points

    point.cover!(@organizer)
    assert point.reload.covered?
    assert_equal @organizer, point.covered_by
    assert point.covered_at.present?
    assert_equal :covered, point.state

    point.uncover!(@organizer)
    assert_not point.reload.covered?
    assert_nil point.covered_by_id
    assert_nil point.covered_at
    assert_equal :pending, point.state
  end

  test "cover! / uncover! par un NON-organisateur lèvent l'exception dédiée" do
    point, = three_points

    assert_raises(AgendaItem::NotOrganizer) { point.cover!(@lecteur) }
    assert_not point.reload.covered?

    point.cover!(@organizer)
    assert_raises(AgendaItem::NotOrganizer) { point.uncover!(@lecteur) }
    assert point.reload.covered?
  end

  test "une PAUSE ne se marque pas traitée" do
    Current.user = @organizer
    pause = @entry.agenda_items.create!(kind: "pause", duration_minutes: 45)
    Current.user = nil

    assert_raises(ArgumentError) { pause.cover!(@organizer) }
    assert_not pause.reload.covered?
    assert_equal :pause, pause.state
  end

  test "LE CŒUR — marquer traité un point qui n'est PAS le point courant ne déplace pas le curseur" do
    weather, budget, = three_points
    @entry.start_meeting!(@organizer)
    @entry.move_to_agenda_item!(weather, @organizer)
    from = @entry.reload.current_agenda_item_since

    budget.cover!(@organizer)

    assert_equal weather.id, @entry.reload.current_agenda_item_id, "le curseur n'a pas bougé"
    assert_equal from, @entry.current_agenda_item_since, "ni son horodatage"
    assert budget.reload.covered?
  end

  test "cover! du point COURANT vaut « terminer » : il avance au premier point NON TRAITÉ" do
    weather, budget, misc = three_points
    @entry.start_meeting!(@organizer)
    @entry.move_to_agenda_item!(weather, @organizer)

    # Budget a été réglé au café : il est déjà soldé, le curseur doit l'enjamber.
    budget.cover!(@organizer)
    weather.cover!(@organizer)

    assert_equal misc.id, @entry.reload.current_agenda_item_id
    assert weather.reload.covered?
  end

  test "quand il n'y a plus rien à traiter en aval, le curseur se libère" do
    weather, budget, misc = three_points
    @entry.start_meeting!(@organizer)
    @entry.move_to_agenda_item!(weather, @organizer)
    budget.cover!(@organizer)
    misc.cover!(@organizer)

    weather.cover!(@organizer)

    assert_nil @entry.reload.current_agenda_item_id
    assert_nil @entry.current_agenda_item_since
  end

  test "« Terminer ce point » passe par cover! — le point courant finit traité" do
    weather, budget, = three_points
    @entry.start_meeting!(@organizer)
    @entry.move_to_agenda_item!(weather, @organizer)

    @entry.finish_current_agenda_item!(@organizer)

    assert weather.reload.covered?, "terminer un point le marque traité"
    assert_equal @organizer, weather.covered_by
    assert_equal budget.id, @entry.reload.current_agenda_item_id
  end

  test "passer à un point déjà traité le DÉ-MARQUE — un point en cours n'est pas un point traité" do
    weather, budget, = three_points
    @entry.start_meeting!(@organizer)
    budget.cover!(@organizer)
    assert budget.reload.covered?

    @entry.move_to_agenda_item!(budget, @organizer)

    assert_not budget.reload.covered?
    assert_nil budget.covered_by_id
    assert_equal :current, budget.state
    assert_equal budget.id, @entry.reload.current_agenda_item_id
    assert_equal :pending, weather.reload.state
  end

  test "le point COURANT prime visuellement sur « traité » dans #state" do
    weather, = three_points
    @entry.start_meeting!(@organizer)
    @entry.move_to_agenda_item!(weather, @organizer)
    # Posé à la main (le geste normal déplacerait le curseur) : l'état lu reste
    # :current tant que la réunion en est là.
    weather.update_columns(covered_at: Time.current, covered_by_id: @organizer.id)

    assert_equal :current, weather.reload.state
  end

  test "les scopes covered / uncovered partagent l'ordre du jour" do
    weather, budget, misc = three_points
    budget.cover!(@organizer)

    assert_equal [ budget.id ], AgendaItem.covered.where(schedule_entry_id: @entry.id).pluck(:id)
    assert_equal [ weather.id, misc.id ].sort, AgendaItem.uncovered.where(schedule_entry_id: @entry.id).pluck(:id).sort
    assert_equal 3, @entry.agenda_points_count
    assert_equal 1, @entry.agenda_covered_count
  end

  test "« abordé » est un fait du passé : le curseur le pose, rien ne l'efface" do
    weather, budget, = three_points
    @entry.start_meeting!(@organizer)

    # Traité HORS séance : le curseur n'y est jamais passé.
    budget.cover!(@organizer)
    assert_not budget.reload.addressed?

    # Traité EN séance : le curseur s'y est arrêté.
    @entry.move_to_agenda_item!(weather, @organizer)
    assert weather.reload.addressed?
    set = weather.addressed_at
    weather.cover!(@organizer)
    weather.uncover!(@organizer)
    assert_equal set, weather.reload.addressed_at, "on n'efface pas un passage"
  end
  # ── LE DESCRIPTIF (#1254), et ce qui le distingue de la note ────────────────

  test "un point porte un descriptif riche, relu tel qu'il a été écrit" do
    Current.user = @organizer
    item = @entry.agenda_items.create!(kind: "point", title: "Budget 2026",
                                       description: "<p>On arbitre la pépinière avant l'hiver.</p>")

    assert item.reload.description?
    assert_equal "On arbitre la pépinière avant l'hiver.", item.description_text
    assert_includes item.description_html, "pépinière"
    # La NOTE du point n'est pas touchée : deux surfaces, deux moments.
    assert_not item.note?
  end

  test "un descriptif OUVERT mais laissé vide ne dit rien — et ne crée aucun rich text" do
    Current.user = @organizer
    item = @entry.agenda_items.create!(kind: "point", title: "Divers", description: "<div><br></div>")

    assert_not item.description?
    assert_equal "", item.description_text
    assert_equal 0, ActionText::RichText.where(record_type: "AgendaItem", record_id: item.id).count,
                 "l'éditeur est dans le formulaire même replié : son vide habillé ne doit rien écrire"
  end

  test "vider le descriptif d'un point le SUPPRIME (vider est un geste humain)" do
    Current.user = @organizer
    item = @entry.agenda_items.create!(kind: "point", title: "Budget 2026", description: "<p>Contexte.</p>")
    assert_equal 1, ActionText::RichText.where(record_type: "AgendaItem", record_id: item.id).count

    item.update!(description: "<div><br></div>")

    assert_not item.description?, "l'objet en mémoire garde la cible détruite"
    assert_not item.reload.description?
    assert_equal 0, ActionText::RichText.where(record_type: "AgendaItem", record_id: item.id).count
  end

  test "supprimer un point emporte son descriptif — aucun rich text orphelin" do
    Current.user = @organizer
    item = @entry.agenda_items.create!(kind: "point", title: "Budget 2026", description: "<p>Contexte.</p>")
    id = item.id
    assert_equal 1, ActionText::RichText.where(record_type: "AgendaItem", record_id: id).count

    item.destroy!

    assert_equal 0, ActionText::RichText.where(record_type: "AgendaItem", record_id: id).count
  end

  test "une pause n'a JAMAIS de descriptif — on ne décrit pas un café" do
    Current.user = @organizer
    pause = @entry.agenda_items.new(kind: "pause", duration_minutes: 45, description: "<p>Tartes.</p>")

    assert_not pause.valid?
    assert pause.errors[:description].any?
    assert_equal "Description doit être vide", pause.errors.full_messages.first

    # Un descriptif VIDE sur une pause n'est pas un descriptif : elle reste valide.
    assert @entry.agenda_items.new(kind: "pause", duration_minutes: 45, description: "<div><br></div>").valid?
  end

  test "écrire un descriptif passe la garde D2 : réservé aux organisateurs" do
    Current.user = @organizer
    item = @entry.agenda_items.create!(kind: "point", title: "Budget 2026")

    Current.user = @lecteur
    assert_raises(AgendaItem::NotOrganizer) { item.update!(description: "<p>Intrusion.</p>") }
    Current.user = nil
    assert_not item.reload.description?
  end
end
