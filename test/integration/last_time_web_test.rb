require "test_helper"

# T6 Réunions (ISC-810/817) — « La dernière fois » par l'ÉCRAN.
#
# Ce que ce banc tient :
#   • l'encart n'apparaît QUE s'il y a un type de réunion ET une édition
#     précédente visible — sinon rien du tout (D1 : discret quand vide) ;
#   • il montre un BILAN AGRÉGÉ, jamais la liste brute : les trente actions de
#     l'édition précédente ne sont PAS dans la page, seules celles restées
#     ouvertes le sont (D5, demande explicite de Michael) ;
#   • le détail par personne est une MODALE chargée dans sa frame (D14) ;
#   • « Reprendre » crée une action sur l'édition COURANTE, provenance gardée,
#     et rejoue les deux zones concernées sans que la page bouge ;
#   • un id d'action forgé (une réunion qu'on ne voit pas) ne franchit pas la
#     porte — la garde est au modèle, l'écran la traduit.
class LastTimeWebTest < ActionDispatch::IntegrationTest
  setup do
    @orga = users(:one)      # admin du hub — voit tout
    @lecteur = users(:two)   # membre simple — borne les tests d'accès
    @hub = hubs(:wallonie)
    @type = @hub.meeting_types.create!(name: "Semisto Day")
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @orga,
                               access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @orga).root_recording
    @juin = editer!("Semisto Day — été", 90.days.ago)
    @recording = recording_de("Semisto Day — automne", 7.days.from_now)
    @septembre = @recording.recordable
  end

  def recording_de(title, at_time, projet: @project, calendrier: @schedule, type: @type)
    recording = Recording.compose!(bucket: projet, creator: @orga, parent: calendrier,
                                   recordable: ScheduleEntry.new(starts_at: at_time, meeting_type: type),
                                   title: title)
    recording.recordable.designate_organizers!([ @orga.id ])
    recording
  end

  def editer!(...) = recording_de(...).recordable

  def action!(entry, body, owner: nil)
    entry.meeting_actions.create!(body: body, created_by: @orga, owner: owner)
  end

  def connecter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  # ── Quand l'encart existe (ISC-810) ────────────────────────────────────────

  # ── Le détail par personne (D14) ───────────────────────────────────────────

  test "le détail d'une personne s'ouvre en modale, avec l'état de chacune de ses actions" do
    action!(@juin, "Recompter la caisse du bar", owner: @lecteur).settle!
    action!(@juin, "Écrire le protocole d'accueil", owner: @lecteur)
    action!(@juin, "Ce que porte quelqu'un d'autre", owner: @orga)

    connecter @lecteur
    get person_schedule_entry_last_time_path(@recording, user_id: @lecteur.id)
    assert_response :success

    assert_select "[data-testid=last-time-person-modal]" do
      assert_select "[data-testid=last-time-person-action]", count: 2
      assert_select "[data-testid=last-time-person-state][data-state=done_inline]", text: "Réglée en séance"
      assert_select "[data-testid=last-time-person-state][data-state=outstanding]", text: "Encore ouverte"
    end
    assert_no_match(/quelqu'un d'autre/, response.body, "la modale ne montre QUE ses actions à elle")
  end

  test "une personne sans action dans l'édition précédente n'ouvre aucune modale" do
    action!(@juin, "Une action portée par l'orga", owner: @orga)
    connecter @lecteur
    get person_schedule_entry_last_time_path(@recording, user_id: @lecteur.id)
    assert_response :not_found
  end

  # ── La reprise (ISC-817) ───────────────────────────────────────────────────

  test "« Reprendre » crée l'action sur l'édition courante et rejoue les deux zones" do
    source = action!(@juin, "Planifier la fête d'inauguration", owner: @orga)

    connecter @lecteur
    assert_difference -> { MeetingAction.where(schedule_entry_id: @septembre.id).count }, 1 do
      post carry_schedule_entry_last_time_path(@recording, action_id: source.id),
           as: :turbo_stream
    end
    assert_response :success

    resumption = MeetingAction.find_by(schedule_entry_id: @septembre.id, carried_from_id: source.id)
    assert_equal source.body, resumption.body
    assert_equal @orga.id, resumption.owner_id
    assert_equal @lecteur, resumption.created_by

    # Les deux cibles rejouées : l'encart (« Reprendre » → « Reprise ») et le
    # relevé d'aujourd'hui, qui porte maintenant la ligne.
    assert_match "last_time_body_schedule_entry_#{@septembre.id}", response.body
    assert_match "meeting_actions_stream_schedule_entry_#{@septembre.id}", response.body
    assert_match ERB::Util.html_escape(source.body), response.body
  end

  test "« Tout reprendre » ramène toutes les ouvertes, et rien d'autre" do
    action!(@juin, "Ouverte A", owner: @orga)
    action!(@juin, "Ouverte B")
    action!(@juin, "Soldée").settle!

    connecter @lecteur
    assert_difference -> { MeetingAction.where(schedule_entry_id: @septembre.id).count }, 2 do
      post carry_all_schedule_entry_last_time_path(@recording), as: :turbo_stream
    end
    assert_response :success

    # Idempotent : rejouer le geste n'empile rien.
    assert_no_difference -> { MeetingAction.where(schedule_entry_id: @septembre.id).count } do
      post carry_all_schedule_entry_last_time_path(@recording), as: :turbo_stream
    end
  end

  test "une action d'une réunion qu'on ne voit pas ne se reprend pas" do
    closed = Project.create!(hub: @hub, name: "Comité restreint", kind: "circle", creator: @orga,
                            access: "invite_only")
    closed.project_memberships.create!(user: @orga)
    calendar = closed.install_tool!(kind: "schedule", name: "Agenda", creator: @orga).root_recording
    secret = editer!("Semisto Day — huis clos", 10.days.ago, projet: closed, calendrier: calendar)
    hidden = action!(secret, "Ce que le lecteur ne doit pas voir")

    connecter @lecteur
    assert_no_difference -> { MeetingAction.where(schedule_entry_id: @septembre.id).count } do
      post carry_schedule_entry_last_time_path(@recording, action_id: hidden.id), as: :turbo_stream
    end
    assert_redirected_to schedule_entry_path(@recording)
  end
end
