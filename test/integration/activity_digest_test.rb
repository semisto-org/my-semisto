require "test_helper"

# 2026-10-28 (Michael) — « Activité » = L'ESSENTIEL d'une période : messages
# publiés, événements qui ont eu lieu (et qui y était), tâches terminées, heures
# prestées. Le bruit (créations de tâches, déplacements) reste dans le fil complet.
#
# v2 : l'essentiel du hub et de l'onglet d'un projet est servi en React (le
# contenu se teste dans `api_my_essentials_test.rb`). Ce banc garde les adresses
# v1 : elles redirigent vers l'écran React, sauf dans le cadre paresseux de la
# page v1 d'un projet, qui rend encore l'essentiel.
class ActivityDigestTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    @todoset = @project.install_tool!(kind: "todoset", name: "Tâches", creator: @user).root_recording
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    @list = Recording.compose!(bucket: @project, creator: @user, parent: @todoset, title: "Liste", recordable: Todolist.new)

    @private = Project.create!(hub: @hub, name: "Projet secret", kind: "circle", creator: users(:two), access: "invite_only")
  end

  def publish_message(title, at: Time.current, bucket: @project, parent: @board)
    r = Recording.compose!(bucket: bucket, creator: @user, parent: parent, title: title, recordable: Message.new(body: "Corps de #{title}"))
    r.update_columns(created_at: at)
    r
  end

  def todo(title, completed_at: nil)
    Recording.compose!(bucket: @project, creator: @user, parent: @list, title: title,
                       recordable: Todo.new(completed: completed_at.present?, completed_at: completed_at,
                                            completer: (@user if completed_at)))
  end

  def evenement(title, starts_at:, cancelled: false)
    entry = ScheduleEntry.new(starts_at: starts_at, ends_at: starts_at + 1.hour,
                              cancelled_at: (Time.current if cancelled))
    Recording.compose!(bucket: @project, creator: @user, parent: @schedule, title: title, recordable: entry)
    entry
  end

  def pointer(hours, worked_on:, user: @user)
    Recording.compose!(bucket: @project, creator: user, parent: nil, title: "Pointage",
                       recordable: Timesheet.new(user: user, hours: hours, worked_on: worked_on, billable: false))
  end

  test "l'adresse v1 de l'Activité redirige vers l'essentiel React, période et filtres gardés" do
    get activity_path
    assert_redirected_to "/app/activity"

    get activity_path(period: 30, project_id: @project.id, person_id: users(:two).id)
    assert_redirected_to "/app/activity?period=30&person_id=#{users(:two).id}&project_id=#{@project.id}"

    get activity_path(period: 14, q: "ignoré", autre: "x")
    assert_redirected_to "/app/activity?period=14"
  end

  test "le fil complet v1 reste servi, et son lien vers l'essentiel mène à l'écran React" do
    get activity_feed_path
    assert_response :success
    assert_select "a[href=?]", activity_path(project_id: nil, person_id: nil)
  end

  test "l'onglet Activité d'un projet, visité en page, redirige vers l'écran React" do
    get project_activity_path(@project)
    assert_redirected_to "/app/projects/#{@project.id}/activity"

    get project_activity_path(@project, period: 30)
    assert_redirected_to "/app/projects/#{@project.id}/activity?period=30"
  end

  test "dans le cadre paresseux de la page v1 du projet, l'essentiel se rend encore, et le fil complet à part" do
    publish_message("Annonce du projet", at: 1.day.ago)
    get project_activity_path(@project), headers: { "Turbo-Frame" => "projet-activite" }
    assert_response :success
    assert_select "turbo-frame#projet-activite [data-testid=activity-digest]", 1
    assert_select "[data-testid=digest-message]", 1
    assert_select "[data-testid=digest-feed-link][href=?][data-turbo-frame=projet-activite]", feed_project_activity_path(@project)

    get feed_project_activity_path(@project)
    assert_response :success
    assert_select "turbo-frame#projet-activite [data-testid=feed-essentials-link]", 1
  end

  test "un projet fermé dont on n'est pas membre reste introuvable, même dans le cadre" do
    Membership.where(user: @user, hub: @hub).update_all(role: "member")
    get project_activity_path(@private), headers: { "Turbo-Frame" => "projet-activite" }
    assert_response :not_found
  end
end
