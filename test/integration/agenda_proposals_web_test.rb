require "test_helper"

# ISC-1576→1582 — les PROPOSITIONS par l'ÉCRAN : la section rendue à qui doit la
# voir, le formulaire à qui peut proposer, les gestes d'organisateur traduits
# (403 pour un POST forgé, jamais 500), la modale de report qui NOMME sa cible ou
# dit qu'il n'y en a pas — et chaque mutation diffusée chez les abonnés.
class AgendaProposalsWebTest < ActionDispatch::IntegrationTest
  include ActionCable::TestHelper

  setup do
    @organizer = users(:one)
    @participant = users(:two)
    @hub = hubs(:wallonie)
    @lecteur = User.create!(email_address: "lecteur-web-prop@example.com", password: "password", full_name: "Lou Lecteur")
    Membership.create!(user: @lecteur, hub: @hub, role: "member")
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @organizer)
    [ @organizer, @participant, @lecteur ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @organizer).root_recording
    @type = @hub.meeting_types.create!(name: "Semisto Day")
    @entry = reunion!("Semisto Day — automne", 3.days.from_now)
    @recording = @entry.recording
    @entry.designate_organizers!([ @organizer.id ])
    @entry.designate_participants!([ @participant.id ])
  end

  teardown { Current.user = nil }

  def reunion!(title, at_time)
    Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: at_time, ends_at: at_time + 3.hours, meeting_type: @type),
      title: title).recordable
  end

  def sign_in(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def proposition!(title = "Budget pépinière")
    Current.user = @participant
    @entry.agenda_proposals.create!(author: @participant, title: title)
  ensure
    Current.user = nil
  end

  def flux = Turbo::StreamsChannel.send(:stream_name_from, [ @entry, :proposals ])

  # ── ISC-1576 — la section, à part, et à qui ────────────────────────────────

  # ── ISC-1575 — déposer ─────────────────────────────────────────────────────

  test "le participant propose : la section est rejouée et diffusée ; un titre vide rejoue le formulaire en 422" do
    sign_in @participant
    assert_difference -> { @entry.agenda_proposals.count }, 1 do
      assert_broadcasts flux, 1 do
        post schedule_entry_agenda_proposals_path(@recording),
             params: { agenda_proposal: { title: "Budget pépinière", description: "Deux devis." } }
      end
    end
    assert_response :success
    assert_match "Budget pépinière", response.body

    assert_no_difference -> { AgendaProposal.count } do
      post schedule_entry_agenda_proposals_path(@recording), params: { agenda_proposal: { title: "" } }
    end
    assert_response :unprocessable_content
  end

  test "un lecteur qui forge le POST reçoit 403, rien n'est créé" do
    sign_in @lecteur
    assert_no_difference -> { AgendaProposal.count } do
      post schedule_entry_agenda_proposals_path(@recording), params: { agenda_proposal: { title: "Intrusion" } }
    end
    assert_response :forbidden
  end

  # ── ISC-1578 — valider ─────────────────────────────────────────────────────

  test "l'organisateur valide : les deux sections sont rejouées, le point est en fin d'ODJ" do
    prop = proposition!
    sign_in @organizer
    post accept_schedule_entry_agenda_proposal_path(@recording, prop), as: :turbo_stream
    assert_response :success
    assert_match "agenda_stream", response.body
    assert_equal [ "Budget pépinière" ], @entry.agenda_items.reload.map(&:title)
    assert_not AgendaProposal.exists?(prop.id)
  end

  test "le participant qui forge valider / reporter / supprimer la proposition d'un autre reçoit 403" do
    Current.user = @organizer
    prop = @entry.agenda_proposals.create!(author: @organizer, title: "Point de l'orga")
    Current.user = nil
    sign_in @participant
    post accept_schedule_entry_agenda_proposal_path(@recording, prop)
    assert_response :forbidden
    post postpone_schedule_entry_agenda_proposal_path(@recording, prop)
    assert_response :forbidden
    get postponement_schedule_entry_agenda_proposal_path(@recording, prop)
    assert_response :forbidden
    delete schedule_entry_agenda_proposal_path(@recording, prop)
    assert_response :forbidden
    assert AgendaProposal.exists?(prop.id)
  end

  # ── ISC-1579/1580 — reporter, et prévenir quand c'est impossible ────────────

  test "la modale de report nomme la prochaine édition ; le geste réattache et le dit" do
    target = reunion!("Semisto Day — décembre", 20.days.from_now)
    prop = proposition!
    sign_in @organizer

    get postponement_schedule_entry_agenda_proposal_path(@recording, prop)
    assert_response :success
    assert_select "[data-testid=proposal-postpone-target]", text: /Semisto Day — décembre/
    assert_select "[data-testid=proposal-postpone-confirm]"

    post postpone_schedule_entry_agenda_proposal_path(@recording, prop), as: :turbo_stream
    assert_response :success
    assert_match "Reporté à « Semisto Day — décembre »", response.body
    assert_equal target.id, prop.reload.schedule_entry_id
  end

  test "sans prochaine édition, la modale PRÉVIENT et n'offre pas de bouton ; le POST forgé est refusé avec le message" do
    prop = proposition!
    sign_in @organizer

    get postponement_schedule_entry_agenda_proposal_path(@recording, prop)
    assert_response :success
    assert_select "[data-testid=proposal-postpone-impossible]",
                  text: /Aucune prochaine réunion « Semisto Day » n'est planifiée : planifie-la d'abord/
    assert_select "[data-testid=proposal-postpone-confirm]", count: 0

    post postpone_schedule_entry_agenda_proposal_path(@recording, prop), as: :turbo_stream
    assert_response :unprocessable_content
    assert_match "Aucune prochaine réunion", response.body
    assert_equal @entry.id, prop.reload.schedule_entry_id
  end

  # ── ISC-1581 — supprimer / retirer, confirmé ───────────────────────────────

  test "la modale de suppression nomme la proposition ; l'auteur retire la sienne" do
    prop = proposition!
    sign_in @participant
    get deletion_schedule_entry_agenda_proposal_path(@recording, prop)
    assert_response :success
    assert_select "[data-testid=proposal-delete-modal] h3", text: "Retirer ta proposition ?"
    assert_select "[data-testid=proposal-delete-subject]", text: "Budget pépinière"

    assert_broadcasts flux, 1 do
      delete schedule_entry_agenda_proposal_path(@recording, prop), as: :turbo_stream
    end
    assert_response :success
    assert_not AgendaProposal.exists?(prop.id)
  end

  test "un participant désigné en LECTURE sur le projet voit le formulaire et propose (décision 29/09)" do
    guest = User.create!(email_address: "invite-web@example.com", password: "password", full_name: "Iris Invitée")
    Membership.create!(user: guest, hub: @hub, role: "member")
    @entry.designate_participants!([ @participant.id, guest.id ])
    sign_in guest
    assert_difference -> { @entry.agenda_proposals.count }, 1 do
      post schedule_entry_agenda_proposals_path(@recording), params: { agenda_proposal: { title: "Point d'une invitée" } }
    end
    assert_response :success
  end

  test "l'auteur lit dans ses notifications vers quelle réunion son point a été reporté (décision 29/09)" do
    reunion!("Semisto Day — décembre", 20.days.from_now)
    prop = proposition!
    sign_in @organizer
    post postpone_schedule_entry_agenda_proposal_path(@recording, prop), as: :turbo_stream
    assert_response :success

    sign_in @participant
    get panneau_notifications_path
    assert_response :success
    assert_match "a reporté ton point à", response.body
    assert_match "Semisto Day — décembre", response.body
  end

  test "réunion terminée : le formulaire se ferme, la fiche le dit, le POST forgé repart en 409 (décision 29/09)" do
    proposition!
    @entry.start_meeting!(@organizer)
    @entry.end_meeting!(@organizer)
    sign_in @participant
    assert_no_difference -> { AgendaProposal.count } do
      post schedule_entry_agenda_proposals_path(@recording), params: { agenda_proposal: { title: "Trop tard" } }
    end
    assert_response :conflict
  end
end
