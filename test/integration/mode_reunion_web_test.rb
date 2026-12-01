require "test_helper"

# ISC-1254→1258 (#1255) — LE MODE RÉUNION, à l'écran.
#
# Ce qui se prouve ici : la case du composer, la bascule depuis le menu ··· dans
# les deux sens (et sa confirmation conditionnelle), la DISPARITION des huit
# surfaces de réunion hors mode — vérifiée par l'ABSENCE de leur testid, jamais
# par un `hidden` —, la persistance des six qui restent, et les refus d'un POST
# forgé.
class ModeReunionWebTest < ActionDispatch::IntegrationTest
  setup do
    @organisateur = users(:one)
    @participant = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle",
                               creator: @organisateur, access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @organisateur).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @organisateur, parent: @schedule,
                                    recordable: ScheduleEntry.new(starts_at: 2.days.from_now,
                                                                  ends_at: 2.days.from_now + 3.hours),
                                    title: "Journée pépinière")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @organisateur.id ])
    @entry.designate_participants!([ @participant.id ])
  end

  def connecte(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  # ── ISC-1254 — la case du composer ─────────────────────────────────────────

  test "le composer porte la case, cochée par défaut sur un événement neuf" do
    connecte(@organisateur)
    get new_schedule_schedule_entry_path(@schedule)

    assert_select "[data-testid=meeting-mode-row]"
    assert_select "[data-testid=meeting-mode-toggle][checked=checked]",
                  message: "un événement neuf naît en mode réunion"
  end

  test "décocher la case à la CRÉATION compose un événement hors mode réunion" do
    connecte(@organisateur)
    post schedule_schedule_entries_path(@schedule), params: {
      schedule_entry: { title: "Visite de terrain", meeting_mode: "0",
                        starts_at: 5.days.from_now.strftime("%Y-%m-%dT%H:%M") }
    }
    entry = Recording.where(recordable_type: "ScheduleEntry").order(:id).last.recordable
    assert_not entry.meeting_mode?
  end

  test "décocher la case à l'ÉDITION désactive le mode, sans rien détruire" do
    @entry.agenda_items.create!(kind: "point", title: "Budget", position: 0)
    connecte(@organisateur)

    get edit_schedule_entry_path(@recording)
    assert_select "[data-testid=meeting-mode-toggle][checked=checked]"

    patch schedule_entry_path(@recording), params: {
      schedule_entry: { title: "Journée pépinière", meeting_mode: "0",
                        starts_at: @entry.starts_at.strftime("%Y-%m-%dT%H:%M") }
    }
    assert_not @entry.reload.meeting_mode?
    assert_equal 1, @entry.agenda_items.count, "la bascule ne supprime rien"

    # Et la case revient DÉCOCHÉE — l'écran dit l'état réel.
    get edit_schedule_entry_path(@recording)
    assert_select "[data-testid=meeting-mode-toggle][checked=checked]", count: 0
    # ISC-1257 — le type n'est ni affiché, ni assignable hors mode réunion.
    assert_select "[data-testid=meeting-type-row]",
                  count: 0, message: "le type de réunion ne s'offre pas hors mode réunion"
  end

  test "enregistrer la fiche SANS toucher à la case ne bascule rien, même pour un non-organisateur" do
    connecte(@participant)
    patch schedule_entry_path(@recording), params: {
      schedule_entry: { title: "Journée pépinière", meeting_mode: "1",
                        starts_at: @entry.starts_at.strftime("%Y-%m-%dT%H:%M") }
    }
    assert @entry.reload.meeting_mode?
    assert_equal "Journée pépinière", @recording.reload.title
  end

  # ── ISC-1255 — la bascule au menu ···, dans les deux sens ──────────────────

  test "le menu ··· offre la bascule aux organisateurs, dans le sens de l'état courant" do
    connecte(@organisateur)
    get schedule_entry_path(@recording)
    assert_select "[data-testid=meeting-mode-off]", text: /Désactiver le mode réunion/
    assert_select "[data-testid=meeting-mode-on]", count: 0

    @entry.set_meeting_mode!(false, @organisateur)
    get schedule_entry_path(@recording)
    assert_select "[data-testid=meeting-mode-on]", text: /Activer le mode réunion/
    assert_select "[data-testid=meeting-mode-off]", count: 0
  end

  test "un simple participant ne voit pas l'entrée, et son PATCH forgé est refusé" do
    connecte(@participant)
    get schedule_entry_path(@recording)
    assert_select "[data-testid=meeting-mode-off]", count: 0

    patch meeting_mode_schedule_entry_path(@recording, enabled: false)
    assert_redirected_to schedule_entry_path(@recording)
    assert @entry.reload.meeting_mode?, "la garde du modèle tient, pas l'affordance"
  end

  test "désactiver DEMANDE confirmation quand il y a de la matière — pas quand il n'y en a pas" do
    connecte(@organisateur)
    get schedule_entry_path(@recording)
    assert_select "[data-testid=meeting-mode-form][data-turbo-confirm]",
                  count: 0, message: "rien à masquer, rien à confirmer"

    @entry.agenda_items.create!(kind: "point", title: "Budget", position: 0)
    get schedule_entry_path(@recording)
    assert_select "[data-testid=meeting-mode-form][data-turbo-confirm]" do |elements|
      texte = elements.first["data-turbo-confirm"]
      assert_includes texte, "masqués"
      assert_includes texte, "Rien n'est supprimé", "le texte dit ce qui se passe VRAIMENT"
    end

    # ACTIVER ne se confirme jamais : le geste n'enlève rien.
    @entry.set_meeting_mode!(false, @organisateur)
    get schedule_entry_path(@recording)
    assert_select "[data-testid=meeting-mode-form][data-turbo-confirm]", count: 0
  end

  test "ISC-1256 — l'entrée disparaît pendant la réunion, et le PATCH forgé est refusé" do
    connecte(@organisateur)
    @entry.start_meeting!(@organisateur)

    get schedule_entry_path(@recording)
    assert_select "[data-testid=meeting-mode-off]", count: 0
    assert_select "[data-testid=meeting-mode-on]", count: 0

    patch meeting_mode_schedule_entry_path(@recording, enabled: false)
    assert_redirected_to schedule_entry_path(@recording)
    assert_equal I18n.t("flash.schedule_entries.meeting_mode_running"), flash[:alert]
    assert @entry.reload.meeting_mode?
  end

  # ── ISC-1257 — les huit surfaces qui DISPARAISSENT ─────────────────────────

  test "ISC-1257 — hors mode réunion, aucune surface de réunion n'est RENDUE" do
    type = @hub.meeting_types.create!(name: "Semisto Day")
    @entry.update!(meeting_type: type, starts_at: 3.days.ago, ends_at: 3.days.ago + 2.hours)
    @entry.agenda_items.create!(kind: "point", title: "Budget", position: 0)
    @entry.start_meeting!(@organisateur)
    @entry.end_meeting!(@organisateur)
    @entry.write_minutes_by_hand!(@organisateur, "<p>Le compte rendu</p>")
    MeetingTranscript.deposer_json!(entry: @entry, by: @organisateur,
                                    contenu: [ { "speaker" => "A", "text" => "on commence" } ])
    @entry.set_meeting_mode!(false, @organisateur)

    connecte(@organisateur)
    get schedule_entry_path(@recording)
    assert_response :success

    %w[agenda-section agenda-add-toggle meeting-start meeting-banner meeting-pulse meeting-end
       meeting-held meeting-transcript-section meeting-minutes-section recap-summary-regenerate
       meeting-neighbors last-time event-meeting-type meeting-next-edition
       meeting-projection-link].each do |testid|
      assert_select "[data-testid=#{testid}]", count: 0, message: "#{testid} ne doit pas être rendu hors mode réunion"
    end

    # LE MUR : 404, pas un mur vide.
    get schedule_entry_projection_path(@recording)
    assert_response :not_found
  end

  # ── ISC-1258/1259 — ce qui RESTE reste ─────────────────────────────────────

  test "ISC-1258/1259 — hors mode réunion, les notes, les commentaires, les actions et le reste sont là" do
    @entry.update!(notes: "<p>Prendre les bottes</p>", meeting_point: "Parking de la ferme",
                   starts_at: 3.days.ago, ends_at: 3.days.ago + 4.hours)
    @entry.set_meeting_mode!(false, @organisateur)

    connecte(@organisateur)
    get schedule_entry_path(@recording)
    assert_response :success

    %w[event-details event-notes event-participants meeting-notes meeting-actions-section
       group-timesheets].each do |testid|
      assert_select "[data-testid=#{testid}]", message: "#{testid} doit rester hors mode réunion"
    end
    # Le fil hérité de la spine reste ouvert : c'est là qu'on discute, réunion ou pas.
    assert_select "form[action=?]", schedule_entry_comments_path(@recording)
  end

  test "ISC-1258 — la LOGISTIQUE reste : c'est précisément ce qui sert à une visite de terrain" do
    academy = Project.create!(hub: @hub, name: "Academy", kind: "academy",
                              creator: @organisateur, access: "all_access")
    agenda = academy.install_tool!(kind: "schedule", name: "Agenda", creator: @organisateur).root_recording
    rec = Recording.compose!(bucket: academy, creator: @organisateur, parent: agenda,
                             recordable: ScheduleEntry.new(starts_at: 2.days.from_now),
                             title: "Visite du jardin-forêt")
    entry = rec.recordable
    entry.designate_organizers!([ @organisateur.id ])
    entry.update!(meeting_point: "Parking de la ferme", packing_list: [ "bottes" ])
    entry.set_meeting_mode!(false, @organisateur)

    connecte(@organisateur)
    get schedule_entry_path(rec)
    assert_select "[data-testid=event-logistics]"
    assert_select "[data-testid=agenda-section]", count: 0
  end

  test "ISC-1259 — le pointage des heures s'ouvre sur un événement passé hors mode réunion" do
    @entry.update!(starts_at: 3.days.ago, ends_at: 3.days.ago + 4.hours)
    @entry.set_meeting_mode!(false, @organisateur)
    connecte(@organisateur)

    get schedule_entry_path(@recording)
    assert_select "[data-testid=group-timesheets-open]"

    # À VENIR, hors mode réunion : rien à pointer d'avance.
    @entry.update!(starts_at: 3.days.from_now, ends_at: 3.days.from_now + 4.hours)
    get schedule_entry_path(@recording)
    assert_select "[data-testid=group-timesheets-open]", count: 0
  end

  # ── ISC-1260 — les refus, traduits ─────────────────────────────────────────

  test "ISC-1260 — un POST forgé sur l'ODJ d'un événement hors mode réunion fait 422" do
    @entry.set_meeting_mode!(false, @organisateur)
    connecte(@organisateur)

    post schedule_entry_agenda_items_path(@recording),
         params: { agenda_item: { kind: "point", title: "Forgé" } }
    assert_response :unprocessable_content
    assert_equal 0, @entry.agenda_items.count
  end

  test "ISC-1260 — la demande de compte rendu d'un événement hors mode réunion fait 422" do
    @entry.update!(starts_at: 3.days.ago, ends_at: 3.days.ago + 2.hours)
    @entry.start_meeting!(@organisateur)
    @entry.end_meeting!(@organisateur)
    @entry.set_meeting_mode!(false, @organisateur)
    connecte(@organisateur)

    post schedule_entry_minutes_path(@recording)
    assert_response :unprocessable_content
  end
end
