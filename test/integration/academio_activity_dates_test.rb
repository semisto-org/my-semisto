require "test_helper"

# 2026-11-27 (Michael) — « Focus sur mon jardin-forêt 03/2027 » s'affichait
# « date à fixer » dans la liste des activités alors que sa semaine (15 au
# 19 mars 2027) était planifiée en séances : la ligne lisait `starts_on` de la
# fiche, que le formulaire ne remplit plus. Les dates viennent des séances.
class AcademioActivityDatesTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)
  end

  test "la ligne d'une session datée par ses séances affiche leurs dates, et la liste les trie par elles" do
    later = session!("Focus mars", starts_at: Time.zone.local(2027, 3, 15, 9), ends_at: Time.zone.local(2027, 3, 19, 17))
    sooner = session!("Taille février", starts_at: Time.zone.local(2027, 2, 6, 9), ends_at: Time.zone.local(2027, 2, 6, 17))
    undated = session!("Sans séance")

    [ academio_activities_path, academio_activity_path(@type) ].each do |path|
      get path
      assert_response :success
      assert_select "[data-testid=activity-row]", text: /Focus mars/ do
        assert_select "[data-testid=activity-row-dates]", text: "15 – 19 mars 2027"
      end
      assert_select "[data-testid=activity-row]", text: /Sans séance/ do
        assert_select "[data-testid=activity-row-dates]", text: "date à fixer"
      end
      names = css_select("[data-testid=activity-row] .font-bold").map { _1.text.squish }
      assert_equal [ sooner, later, undated ].map(&:name), names
    end
  end

  # Michael, même jour : les autres écrans Academy aussi (animateurs, lieux,
  # historique d'un contact, Tâches, filtre de l'annuaire).
  test "animateurs, lieux, historique d'un contact, Tâches et filtre de session lisent les séances (page v1 redirigée vers React : le contenu se prouve par l'API)" do
    lieu = @hub.training_locations.create!(name: "Les 4 Sources")
    anim = @hub.contacts.create!(kind: "person", first_name: "Christophe", last_name: "Taille")
    lea = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Martin")
    focus = session!("Focus mars", starts_at: Time.zone.local(2027, 3, 15, 9), ends_at: Time.zone.local(2027, 3, 19, 17))
    focus.update!(training_location: lieu, facilitator_ids: [ anim.id ])
    focus.install_tool!(kind: "participant_list", name: "Participants", creator: @user)
    Recording.compose!(bucket: focus, creator: @user, parent: focus.training_root,
                       recordable: Participant.new(contact: lea, status: "registered", source: "manual"), title: lea.display_name)

    get academio_facilitators_path
    assert_response :redirect
    assert_match %r{/app/}, response.location
    get academio_venues_path
    assert_response :redirect
    assert_match %r{/app/}, response.location
    get academio_contact_path(anim)
    assert_response :redirect
    assert_match %r{/app/}, response.location
    get academio_contact_path(lea)
    assert_response :redirect
    assert_match %r{/app/}, response.location
    get academio_tasks_path(session_id: focus.id)
    assert_response :redirect
    assert_match %r{/app/}, response.location
    get academio_participants_path
    assert_response :redirect
    assert_match %r{/app/}, response.location
  end

  private

  def session!(name, starts_at: nil, ends_at: nil)
    @type ||= @hub.training_types.create!(name: "Focus")
    project = Project.create!(hub: @hub, name: name, kind: "academy", academy_status: "planned", registration_mode: "closed",
                              creator: @user, access: "invite_only", training_type: @type)
    project.project_memberships.create!(user: @user)
    if starts_at
      schedule = project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
      Recording.compose!(bucket: project, creator: @user, parent: schedule,
                         recordable: ScheduleEntry.new(starts_at: starts_at, ends_at: ends_at), title: "Séance")
    end
    project
  end
end
