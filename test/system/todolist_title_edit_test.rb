require "application_system_test_case"

# Le geste RÉEL demandé par Michael le 2026-10-09 : sur la page d'une liste,
# DOUBLE-cliquer le nom l'ouvre en édition, comme le titre d'une tâche. La
# bascule nom → champ se joue en CSS (`[&[open]>summary]:hidden`) : seul un
# navigateur peut voir que le nom a cédé la place.
class TodolistTitleEditTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    @selected_list = Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                                recordable: Todolist.new, title: "Semis")
    sign_in_as @user
  end

  test "double-cliquer le nom l'ouvre en édition, et le champ REMPLACE le nom" do
    visit todolist_path(@selected_list, ancienne: 1)
    assert_selector "[data-testid=todolist-title]", text: "Semis"
    assert_no_selector "[data-testid=todolist-title-field]", visible: true

    find("[data-testid=todolist-title]").double_click

    assert_selector "[data-testid=todolist-title-field]", visible: true
    assert_no_selector "[data-testid=todolist-title]", visible: true
  end

  test "renommer et enregistrer : on reste sur la page de la liste, avec le nouveau nom" do
    visit todolist_path(@selected_list, ancienne: 1)
    find("[data-testid=todolist-title]").double_click

    find("[data-testid=todolist-title-field]").fill_in with: "Semis d'automne"
    find("[data-testid=todolist-title-submit]").click

    # « On reste sur la page de la liste » : celle de l'écran React, vers laquelle l'app redirige
    # la page v1 de la liste. Le nom neuf se relit ensuite sur la page v1 (`?ancienne=1`).
    assert_current_path %r{\A/app/projects/#{@project.id}/todolists/#{@selected_list.id}}, wait: SERVER_WAIT
    assert_eventually("Semis d'automne") { @selected_list.reload.title }
    visit todolist_path(@selected_list, ancienne: 1)
    assert_selector "[data-testid=todolist-title]", text: "Semis d'automne"
  end
end
