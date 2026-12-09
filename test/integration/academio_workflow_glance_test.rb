require "test_helper"

# 2026-10-28 (Michael) — sur la page Activités, on voit où en est le workflow de
# chaque session (une ligne par carte), et « Cette semaine » rassemble ce que
# les workflows attendent d'ici sept jours.
class AcademioWorkflowGlanceTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)

    @type = @hub.training_types.create!(name: "Taille fruitière")
    @step = @type.workflow_steps.create!(title: "Infos pratiques", phase: "before", anchor: "first_day",
                                         offset_days: -7, at_time: "09:00", position: 0)
    @action = @step.actions.create!(kind: "email", title: "Infos pratiques", subject: "On se voit",
                                    body: "<p>Bonjour</p>", recipients: %w[participants], send_mode: "review")
  end

  test "une session dont le type a un workflow non lancé l'annonce ; sans workflow, rien (page v1 redirigée vers React : le contenu se prouve par l'API)" do
    session!("Taille d'hiver", type: @type)
    session!("Sans type", type: nil)

    get academio_activities_path
    assert_response :redirect
    assert_match %r{/app/}, response.location
  end

  test "une session lancée montre sa phase, sa prochaine échéance et ce qui attend quelqu'un (page v1 redirigée vers React : le contenu se prouve par l'API)" do
    travel_to Time.zone.local(2026, 11, 2, 10) do
      activity = session!("Taille d'hiver", type: @type, started: true)
      run!(activity, "Infos pratiques", due: 2.days.ago, status: "review")
      run!(activity, "Rappel la veille", due: 3.days.from_now, status: "planned", key: "first_day-1")
      run!(activity, "Bilan", due: 30.days.from_now, status: "planned", key: "last_day")

      get academio_activities_path
      assert_response :redirect
      assert_match %r{/app/}, response.location
    end
  end

  test "plus rien d'ouvert : workflow terminé ; une session annulée sort de « Cette semaine » (page v1 redirigée vers React : le contenu se prouve par l'API)" do
    done = session!("Faite", type: @type, started: true)
    run!(done, "Infos pratiques", due: 1.day.ago, status: "done")
    cancelled = session!("Annulée", type: @type, started: true)
    run!(cancelled, "Infos pratiques", due: 1.day.from_now, status: "planned")
    cancelled.update!(academy_status: "cancelled")

    get academio_activities_path
    assert_response :redirect
    assert_match %r{/app/}, response.location
  end

  private

  def session!(name, type:, started: false)
    project = Project.create!(hub: @hub, name: name, kind: "academy", academy_status: "confirmed", registration_mode: "closed",
                              creator: @user, access: "invite_only", training_type: type,
                              workflow_started_at: (Time.current if started))
    project.project_memberships.create!(user: @user)
    project.install_tool!(kind: "participant_list", name: "Participants", creator: @user)
    project
  end

  def run!(project, title, due:, status:, key: "first_day")
    WorkflowRun.create!(project: project, step: @step, action: @action, kind: "email", occurrence_key: key,
                        due_at: due, status: status, title: title)
  end
end
