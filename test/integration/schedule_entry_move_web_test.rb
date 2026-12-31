require "test_helper"

# Michael, 2026-09-30 — « quand je modifie un événement, j'ai besoin de pouvoir
# modifier le projet lié dans le formulaire ». Le composer d'édition porte le
# champ projet partagé ; « Enregistrer » avec un autre projet déménage
# l'événement par `Recording#move_to_project!`, la porte que l'API emprunte
# aussi. Une série part ENTIÈRE ; une occurrence seule quitte sa série.
class ScheduleEntryMoveWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one) # admin du hub
    @other_one = users(:two) # simple membre
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @source = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @user, access: "all_access")
    @target = Project.create!(hub: @hub, name: "Pépinière-école", kind: "circle", creator: @user, access: "all_access")
    [ @source, @target ].each do |p|
      p.project_memberships.create!(user: @user)
      p.project_memberships.create!(user: @other_one)
      p.install_tool!(kind: "schedule", name: "Agenda", creator: @user)
    end
    @schedule = @source.tools.find_by!(kind: "schedule").root_recording
    @recording = Recording.compose!(bucket: @source, creator: @user, parent: @schedule,
                                    recordable: ScheduleEntry.new(starts_at: Time.zone.local(2026, 10, 1, 10)),
                                    title: "Journée plantation")
  end

  def fields(overrides = {})
    { schedule_entry: { title: "Journée plantation", starts_at: "2026-10-01T10:00" } }.deep_merge(overrides)
  end

  test "l'édition porte le champ projet, présélectionné sur le projet actuel" do
    get edit_schedule_entry_path(@recording, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=event-project-select]", 1
    assert_select "[data-testid=event-project-select] option[selected][value='#{@source.id}']", 1
    assert_select "[data-testid=event-project-select] option[value='#{@target.id}']", 1
  end

  test "la création, elle, ne porte pas ce champ" do
    get new_schedule_schedule_entry_path(@schedule, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=event-project-select]", 0
  end

  # Calendrier unique (Michael, 2026-12-15) : il n'y a plus de « projet
  # d'un événement ». Enregistrer depuis l'ancien écran avec un autre
  # projet range l'événement dans l'Agenda du hub, jamais dans ce projet.
  test "calendrier unique : enregistrer avec un autre projet range l'événement dans l'Agenda du hub" do
    patch schedule_entry_path(@recording), params: fields.merge(target_project_id: @target.id)

    qg = @hub.ensure_hq!(@user)
    @recording.reload
    assert_equal qg.id, @recording.bucket_id
    assert_not_equal @target.id, @recording.bucket_id
    assert_equal qg.schedule_root!(creator: @user), @recording.parent
  end

  test "laisser le projet actuel ne déplace rien" do
    patch schedule_entry_path(@recording), params: fields(schedule_entry: { title: "Renommée" }).merge(target_project_id: @source.id)

    assert_equal @source.id, @recording.reload.bucket_id
    assert_equal "Renommée", @recording.title
    assert_equal "Événement mis à jour.", flash[:notice]
  end

  test "calendrier unique : une série part entière dans l'Agenda du hub" do
    series = Recording.compose!(bucket: @source, creator: @user, parent: @schedule,
                               recordable: ScheduleEntry.new(starts_at: Time.zone.local(2026, 10, 5, 9),
                                                             recurrence: "weekly", recurrence_role: "series",
                                                             recurrence_until: Date.new(2026, 11, 30)),
                               title: "Point hebdo")
    RecurrenceExpander.expand!(series.recordable)
    occurrences = series.recordable.series_instances.filter_map(&:recording)
    assert_operator occurrences.size, :>, 1

    patch schedule_entry_path(occurrences.first),
          params: fields(schedule_entry: { title: "Point hebdo", starts_at: "2026-10-05T09:00" })
                    .merge(target_project_id: @target.id, recurring_scope: "all")

    qg = @hub.ensure_hq!(@user)
    assert_equal qg.id, series.reload.bucket_id
    series.recordable.reload.series_instances.filter_map(&:recording).each do |r|
      assert_equal qg.id, r.bucket_id, "occurrence #{r.id} restée dans l'ancien projet"
    end
    assert_equal [ @recording.id ],
                 @source.recordings.where(recordable_type: "ScheduleEntry", status: "active").pluck(:id)
  end

  test "un projet où l'on n'écrit pas est refusé, et rien n'est écrit" do
    secret = Project.create!(hub: @hub, name: "Secret", kind: "circle", creator: @user, access: "invite_only")
    secret.project_memberships.create!(user: @user)
    sign_in_as @other_one
    post switch_hub_path(@hub)

    get edit_schedule_entry_path(@recording, ancienne: 1)
    assert_select "[data-testid=event-project-select] option[value='#{secret.id}']", 0

    patch schedule_entry_path(@recording), params: fields(schedule_entry: { title: "Piratée" }).merge(target_project_id: secret.id)
    assert_response :not_found
    assert_equal @source.id, @recording.reload.bucket_id
    assert_equal "Journée plantation", @recording.title
  end
end
