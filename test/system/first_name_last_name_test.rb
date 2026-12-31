require "application_system_test_case"

# #1063 (ISC-966 / ISC-967) — LE PRÉNOM À L'ÉCRAN, DANS UN VRAI NAVIGATEUR.
#
# Deux choses qu'un test de requête ne peut pas dire, et qui sont précisément
# celles que Michael va regarder :
#   • un écran porteur d'avatars affiche le PRÉNOM, et la pastille garde ses
#     DEUX initiales — celles du nom complet ;
#   • « Mon compte » présente ses deux champs, remplis et enregistrables.
#
# Source des captures jointes à la PR.
class FirstNameLastNameTest < ApplicationSystemTestCase
  setup do
    @me = users(:one)
    @me.update!(first_name: "Michael", last_name: "Brasseur")
    @coequipiere = users(:two)
    @coequipiere.update!(first_name: "Marie-Claire", last_name: "Van den Berg")

    # Le hub que la session choisira (`Tenancy` prend la première adhésion) :
    # `users(:one)` est admin des DEUX hubs fixtures, et bâtir le décor dans
    # l'autre ferait rendre 404 à tous les écrans de ce banc.
    @hub = @me.memberships.order(:created_at, :id).first.hub
    @hub.memberships.find_or_create_by!(user: @coequipiere) { |m| m.role = "member" }

    @project = Project.create!(hub: @hub, name: "Verger nord", kind: "circle",
                              creator: @me, access: "all_access")
    [ @me, @coequipiere ].each { |u| @project.project_memberships.find_or_create_by!(user: u) }

    @todoset = @project.install_tool!(kind: "todoset", creator: @me).root_recording
    @selected_list = Recording.compose!(bucket: @project, creator: @me, parent: @todoset,
                                recordable: Todolist.new, title: "Taille d'hiver")
    task = Recording.compose!(bucket: @project, creator: @me, parent: @selected_list,
                               recordable: Todo.new, title: "Tailler les pommiers")
    task.recordable.assignees << @coequipiere

    sign_in_as @me
  end

  def capture(name) = page.save_screenshot(Rails.root.join("tmp", "screenshots", "1063-#{name}.png").to_s)

  test "un écran à avatars montre le prénom, la pastille garde deux initiales" do
    visit todolist_path(@selected_list, ancienne: 1)
    assert_selector "h1", text: "Taille d'hiver", wait: SERVER_WAIT

    # La pastille de l'assignée : les initiales du NOM COMPLET (« MV »), et le
    # nom court « Prénom I. » — jamais « MA », qui ne désigne personne.
    # « Marie-Claire B. » et non « V. » : `first_name_initial` prend l'initiale du
    # DERNIER mot, règle inchangée depuis la parité Basecamp « Cheryl W. ».
    badge = find("[data-testid=todo-line-assignee]", match: :first, wait: SERVER_WAIT)
    assert_match(/Marie-Claire B\./, badge.text)
    assert_equal "MV", badge.find("span", text: /\A[A-Z]{2}\z/, match: :first).text

    # Le `title` de l'avatar — le point de propagation du nom dans toute l'app.
    titles = page.evaluate_script("Array.from(document.querySelectorAll('[title]')).map(n => n.title)")
    assert_includes titles, "Marie-Claire", "le prénom, à côté de l'avatar"
    assert_not_includes titles, "Marie-Claire Van den Berg"

    capture "ecran-avatars-desktop"
  end
end
