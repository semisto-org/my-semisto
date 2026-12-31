require "test_helper"

# Hotfix — cliquer le TITRE d'une liste affichait « Content missing » au lieu
# d'ouvrir la page de la liste. Signalé par Michael sur la production, le
# 2026-08-28, depuis `/todosets/1512`.
#
# La cause n'est pas le lien mais son CONTEXTE. Le titre vit dans le
# `<turbo-frame id="todolist_<id>">` qui sert aux mises à jour en place de la
# liste (renommage, ajout de tâche, glisser). Sans sortie explicite, Turbo
# cherche ce même cadre dans la réponse de `/todolists/:id` — qui n'en contient
# aucun — et remplace le bloc par son message d'échec.
#
# Ce test épingle les DEUX moitiés du contrat, parce que corriger l'une sans
# tenir l'autre ferait revenir le défaut : le permalien sort du cadre, ET la
# page d'arrivée n'a pas de cadre à offrir. Le jour où quelqu'un ajoute un
# `turbo-frame` à la page d'une liste, ce test le lui dira.
class TodolistPermalinkTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Chantier", kind: "circle", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    @selected_list = Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                                recordable: Todolist.new, title: "Annulation du cursus")
  end

  test "le titre d'une liste SORT du cadre : sans ça, Turbo rend « Content missing »" do
    get todoset_path(@todoset, ancienne: 1)
    assert_response :success

    link = css_select("[data-testid=todolist-permalink]").first
    assert link, "le titre de la liste doit porter son testid de permalien"
    assert_equal todolist_path(@selected_list), link["href"]
    assert_equal "_top", link["data-turbo-frame"],
      "sans `_top`, Turbo cherche `todolist_#{@selected_list.id}` dans la réponse et n'y trouve rien"
  end

  test "le titre est bien DANS le cadre de la liste — c'est ce qui rend `_top` nécessaire" do
    get todoset_path(@todoset, ancienne: 1)

    assert_select "turbo-frame##{"todolist_#{@selected_list.id}"} [data-testid=todolist-permalink]", 1,
      "si le permalien sortait du cadre, `_top` deviendrait inutile et ce test devrait être revu"
  end

  test "la page d'une liste n'offre AUCUN cadre du nom que Turbo chercherait" do
    get todolist_path(@selected_list, ancienne: 1)
    assert_response :success

    assert_select "turbo-frame##{"todolist_#{@selected_list.id}"}", 0,
      "cette page n'a pas de cadre homonyme : c'est pourquoi le permalien doit viser `_top`"
  end
end
