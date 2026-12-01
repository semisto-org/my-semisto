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

  test "une session dont le type a un workflow non lancé l'annonce ; sans workflow, rien" do
    session!("Taille d'hiver", type: @type)
    session!("Sans type", type: nil)

    get academio_activities_path
    assert_response :success
    assert_select "[data-testid=activity-row]", text: /Taille d'hiver/ do
      assert_select "[data-testid=activity-workflow-to-start]", text: "Workflow à lancer"
    end
    assert_select "[data-testid=activity-row]", text: /Sans type/ do
      assert_select "[data-testid=activity-row-workflow]", count: 0
      assert_select "[data-testid=activity-workflow-none]", text: "Pas de workflow"
    end
    assert_select "[data-testid=academio-this-week]", count: 0
  end

  test "une session lancée montre sa phase, sa prochaine échéance et ce qui attend quelqu'un" do
    travel_to Time.zone.local(2026, 11, 2, 10) do
      activity = session!("Taille d'hiver", type: @type, started: true)
      run!(activity, "Infos pratiques", due: 2.days.ago, status: "review")
      run!(activity, "Rappel la veille", due: 3.days.from_now, status: "planned", key: "first_day-1")
      run!(activity, "Bilan", due: 30.days.from_now, status: "planned", key: "last_day")

      get academio_activities_path
      assert_select "[data-testid=activity-row]", text: /Taille d'hiver/ do
        assert_select "[data-testid=activity-workflow-phase]", text: "Avant"
        assert_select "[data-testid=activity-row-workflow]", text: /Rappel la veille/
        assert_select "[data-testid=activity-workflow-attention]", text: "1 à traiter"
        # 2026-10-31, en liste : six phases, « Préparer » et « Publier » faites, « Avant » en cours.
        assert_select "[data-testid=activity-workflow-stepper] span", 6
        assert_select "[data-testid=activity-workflow-stepper] span.bg-success-500", 2
        assert_select "[data-testid=activity-workflow-stepper] span.bg-loam-700[title=Avant]", 1
      end
      assert_select "[data-testid=activity-list]"

      assert_select "[data-testid=academio-this-week]" do
        titles = css_select("[data-testid=this-week-run]").map { |a| a.text.squish }
        assert_equal 2, titles.size
        assert_match(/Infos pratiques.*À relire/, titles.first)
        assert_match(/Rappel la veille/, titles.second)
        assert_select "a[href=?]", participant_list_workflow_path(activity.training_root), count: 2
      end
    end
  end

  test "plus rien d'ouvert : workflow terminé ; une session annulée sort de « Cette semaine »" do
    done = session!("Faite", type: @type, started: true)
    run!(done, "Infos pratiques", due: 1.day.ago, status: "done")
    cancelled = session!("Annulée", type: @type, started: true)
    run!(cancelled, "Infos pratiques", due: 1.day.from_now, status: "planned")
    cancelled.update!(academy_status: "cancelled")

    get academio_activities_path
    assert_select "[data-testid=activity-row]", text: /Faite/ do
      assert_select "[data-testid=activity-workflow-finished]", text: "Workflow terminé"
    end
    assert_select "[data-testid=academio-this-week]", count: 0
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
