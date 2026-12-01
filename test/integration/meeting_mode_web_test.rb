require "test_helper"

# Phase 12 T3 — le MODE RÉUNION par l'écran : avancement manuel du point
# courant (ISC-828 — 204 + diffusion, 403 forgé, 409 hors réunion), deux
# colonnes + bandeau + Participants pendant (ISC-819/823), Participants sous
# l'en-tête + présents réels après (ISC-820/D12), et séparateurs du fil
# dérivés des horodatages (ISC-829/D15). La preuve du live est comptée par
# `assert_broadcasts` : un abonnement Turbo vaut pour le document entier.
class MeetingModeWebTest < ActionDispatch::IntegrationTest
  include ActionCable::TestHelper

  setup do
    @orga = users(:one)
    @lecteur = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @orga)
    [ @orga, @lecteur ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @orga).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 7.days.from_now.change(hour: 9, min: 30),
                                    ends_at: 7.days.from_now.change(hour: 16, min: 30)),
      title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @orga.id ])
    @entry.designate_participants!([ @orga.id, @lecteur.id ])
    Current.user = @orga
    @meteo = @entry.agenda_items.create!(kind: "point", title: "Météo et tour d'ouverture", duration_minutes: 15, position: 0)
    @bilan = @entry.agenda_items.create!(kind: "point", title: "Bilan du cursus", duration_minutes: 30, position: 1)
    Current.user = nil
  end

  def flux_agenda = Turbo::StreamsChannel.send(:stream_name_from, [ @entry, :agenda ])
  def flux_meeting = Turbo::StreamsChannel.send(:stream_name_from, [ @entry, :meeting ])

  # ── L'avancement manuel (ISC-828) ───────────────────────────────────────────

  test "l'organisateur passe au point puis le termine — 204, diffusion section + bandeau" do
    @entry.start_meeting!(@orga)
    sign_in_as @orga
    post switch_hub_path(@hub)

    assert_broadcasts flux_agenda, 1 do
      assert_broadcasts flux_meeting, 1 do
        patch schedule_entry_current_agenda_item_path(@recording), params: { agenda_item_id: @meteo.id }, as: :json
      end
    end
    assert_response :no_content
    assert_equal @meteo, @entry.reload.current_agenda_item
    assert_not_nil @entry.current_agenda_item_since

    post finish_schedule_entry_current_agenda_item_path(@recording)
    assert_response :no_content
    assert_equal @bilan, @entry.reload.current_agenda_item, "« Terminer ce point » avance au suivant"
  end

  test "un POST forgé par un non-organisateur est un 403, rien ne bouge" do
    @entry.start_meeting!(@orga)
    sign_in_as @lecteur
    post switch_hub_path(@hub)

    patch schedule_entry_current_agenda_item_path(@recording), params: { agenda_item_id: @meteo.id }, as: :json
    assert_response :forbidden
    assert_nil @entry.reload.current_agenda_item_id

    post finish_schedule_entry_current_agenda_item_path(@recording)
    assert_response :forbidden
  end

  test "hors réunion, l'avancement est un 409 — l'état n'existe que pendant" do
    sign_in_as @orga
    post switch_hub_path(@hub)

    patch schedule_entry_current_agenda_item_path(@recording), params: { agenda_item_id: @meteo.id }, as: :json
    assert_response :conflict
    assert_nil @entry.reload.current_agenda_item_id
  end

  # ── La page pendant (ISC-819/823/828) ───────────────────────────────────────

  test "pendant : deux colonnes, actions en colonne principale, sidebar (Participants), bandeau, point courant marqué" do
    @entry.start_meeting!(@orga)
    @entry.move_to_agenda_item!(@bilan, @orga)
    @entry.touch_presence!(@orga)

    sign_in_as @orga
    post switch_hub_path(@hub)
    get schedule_entry_path(@recording)
    assert_response :success

    # ISC-819 — la grille deux colonnes et la sidebar, jamais de w-[Npx] fixe.
    assert_select "[data-testid=meeting-columns].lg\\:grid-cols-5"
    assert_select "[data-testid=meeting-columns] > div.lg\\:col-span-3"
    # ISC-1052 (#1167) — le relevé d'actions a QUITTÉ la sidebar pour la colonne
    # principale : c'est l'objet central d'une réunion (« ça doit devenir
    # vraiment un élément principal sur la page pendant une réunion pour que ce
    # soit plus ergonomique », Michael, 2026-09-09). La sidebar garde les
    # présences, la logistique et « La dernière fois ».
    # Retour Michael (2026-10-26) — le relevé passe dans la colonne de droite,
    # « Qui est là » dans la colonne principale.
    assert_select "[data-testid=meeting-notes-column] [data-testid=meeting-actions-slot]"
    assert_select "[data-testid=meeting-columns] > div.lg\\:col-span-3 [data-testid=meeting-participants]"
    # ISC-1444 (2026-09-21) — plus de sidebar : la colonne de droite est la note
    # du point en cours ; présence sous le titre ; logistique sous la grille.
    assert_select "[data-testid=meeting-sidebar]", count: 0
    assert_select "[data-testid=meeting-notes-column] [data-testid=agenda-note-panel]"
    assert_select "[data-testid=meeting-notes-column] [data-testid=meeting-participants]", count: 0
    assert_select "[data-testid=meeting-below-fold] [data-testid=event-details]"

    # ISC-820 — la présence : l'organisateur (battement frais) a son rond vert,
    # le lecteur (jamais vu) reste gris.
    assert_select "[data-testid=meeting-participant][data-user-id='#{@orga.id}'][data-present=true]"
    assert_select "[data-testid=meeting-participant][data-user-id='#{@lecteur.id}'][data-present=false]"
    assert_select "[data-testid=meeting-organizer-badge]", text: "organise"

    # ISC-823 — le bandeau : durée vivante, point courant, emplacement visio.
    assert_select "[data-testid=meeting-banner]"
    assert_select "[data-testid=meeting-running-since][data-controller~=meeting-clock]"
    assert_select "[data-testid=meeting-visio-slot]"

    # ISC-828 — le point courant marqué dans l'ODJ : chip « en cours », temps
    # affiché (« X min / 30 min prévues »), coche sur le point déjà passé.
    assert_select "[data-testid=agenda-point][data-agenda-current=true]" do
      # Retouche Michael (2026-09-21) : plus de chip « en cours » ; la pilule de
      # durée VIT (« 0 min / 30 min »).
      assert_select "[data-testid=agenda-current-chip]", count: 0
      assert_select "[data-testid=agenda-item-duration][data-live=true]", text: %r{0 min / 30 min}
      assert_select "[data-testid=agenda-current-finish]"
    end
    # ISC-1060 (#1168) — la coche n'est PLUS dérivée de la position : sauter un
    # point ne le rend pas traité. Elle suit désormais l'état du point lui-même.
    assert_select "#row_agenda_item_#{@meteo.id} [data-testid=agenda-status-done]",
                  { count: 0 }, "un point enjambé n'est pas un point traité"
    Current.user = @orga
    @meteo.cover!(@orga)
    Current.user = nil
    get schedule_entry_path(@recording)
    assert_select "#row_agenda_item_#{@meteo.id} [data-testid=agenda-item-cover][data-covered=true]",
                  { count: 1 }, "marqué traité, le point porte la coche pleine"
    assert_select "[data-testid=agenda-item-make-current]", { minimum: 1 }

    # D11 — le fil reste visible pendant.
    assert_select "[data-testid=comment-thread]"
  end

  test "avant : ni grille, ni sidebar, ni section Participants — l'agencement historique" do
    sign_in_as @orga
    post switch_hub_path(@hub)
    get schedule_entry_path(@recording)
    assert_response :success

    assert_select "[data-testid=meeting-columns]", count: 0
    assert_select "[data-testid=meeting-sidebar]", count: 0
    assert_select "[data-testid=meeting-participants]", count: 0
    assert_select "[data-testid=agenda-item-make-current]", count: 0
    assert_select "[data-testid=agenda-status-done]", count: 0
  end

  # ── La page après (ISC-820/829, D12/D15) ────────────────────────────────────

  test "après : Participants sous l'en-tête avec présents réels, séparateurs dans le fil" do
    # Le déroulé : un commentaire avant, la réunion (le lecteur y est vu),
    # un commentaire pendant, la fin, un commentaire après.
    commenter "Je voudrais qu'on parle du bar en self-service.", at: 2.days.ago
    @entry.update!(meeting_started_at: 3.hours.ago)
    @entry.touch_presence!(@lecteur)
    commenter "Je suis la réunion à distance.", at: 2.hours.ago
    @entry.update!(meeting_ended_at: 1.hour.ago)
    commenter "Merci pour la journée !", at: 10.minutes.ago

    sign_in_as @orga
    post switch_hub_path(@hub)
    get schedule_entry_path(@recording)
    assert_response :success

    # D12 — la section vit sous l'en-tête, plus de grille ni de sidebar.
    assert_select "[data-testid=meeting-columns]", count: 0
    assert_select "[data-testid=meeting-participants]", count: 1
    # Retour Michael (2026-10-26) — plus de phrase : une coche sur l'avatar du
    # présent réel, expliquée au survol ; plus de légende « Rond vert ».
    assert_select "[data-testid=meeting-attendees]", count: 0
    assert_select "[data-testid=meeting-participant][data-user-id='#{@lecteur.id}'][data-attended=true] [data-testid=meeting-attended-mark][title=?]",
                  "Présent·e pendant la réunion"
    assert_select "[data-testid=meeting-participant][data-user-id='#{@orga.id}'][data-attended=false] [data-testid=meeting-attended-mark]", count: 0
    assert_select "[data-testid=meeting-participants]", text: /Rond vert/, count: 0

    # ISC-829/D15 — DEUX séparateurs, dans l'ordre, chacun devant son groupe.
    assert_select "[data-testid=thread-separator]", count: 2
    body = response.body
    ordre = [ "parle du bar", "Pendant la réunion", "réunion à distance", "Après la réunion", "Merci pour la journée" ]
    positions = ordre.map { |bout| body.index(bout) || flunk("« #{bout} » introuvable dans la page") }
    assert_equal positions.sort, positions, "le fil se lit : avant · séparateur · pendant · séparateur · après"
  end

  test "un fil sans commentaire pendant ni après ne rend aucun séparateur" do
    commenter "Un seul commentaire, avant la réunion.", at: 2.days.ago
    @entry.update!(meeting_started_at: 3.hours.ago, meeting_ended_at: 1.hour.ago)

    sign_in_as @orga
    post switch_hub_path(@hub)
    get schedule_entry_path(@recording)
    assert_select "[data-testid=thread-separator]", count: 0
  end

  private

  def commenter(texte, at:)
    Recording.compose!(bucket: @project, creator: @lecteur, parent: @recording,
                       recordable: Comment.new(body: texte), title: nil)
             .tap { |r| r.update_columns(created_at: at) }
  end
end
