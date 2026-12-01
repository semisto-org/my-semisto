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
class PrenomNomTest < ApplicationSystemTestCase
  setup do
    @moi = users(:one)
    @moi.update!(first_name: "Michael", last_name: "Brasseur")
    @coequipiere = users(:two)
    @coequipiere.update!(first_name: "Marie-Claire", last_name: "Van den Berg")

    # Le hub que la session choisira (`Tenancy` prend la première adhésion) :
    # `users(:one)` est admin des DEUX hubs fixtures, et bâtir le décor dans
    # l'autre ferait rendre 404 à tous les écrans de ce banc.
    @hub = @moi.memberships.order(:created_at, :id).first.hub
    @hub.memberships.find_or_create_by!(user: @coequipiere) { |m| m.role = "member" }

    @projet = Project.create!(hub: @hub, name: "Verger nord", kind: "circle",
                              creator: @moi, access: "all_access")
    [ @moi, @coequipiere ].each { |u| @projet.project_memberships.find_or_create_by!(user: u) }

    @todoset = @projet.install_tool!(kind: "todoset", creator: @moi).root_recording
    @liste = Recording.compose!(bucket: @projet, creator: @moi, parent: @todoset,
                                recordable: Todolist.new, title: "Taille d'hiver")
    tache = Recording.compose!(bucket: @projet, creator: @moi, parent: @liste,
                               recordable: Todo.new, title: "Tailler les pommiers")
    tache.recordable.assignees << @coequipiere

    sign_in_as @moi
  end

  def capture(nom) = page.save_screenshot(Rails.root.join("tmp", "screenshots", "1063-#{nom}.png").to_s)

  test "un écran à avatars montre le prénom, la pastille garde deux initiales" do
    visit todolist_path(@liste)
    assert_selector "h1", text: "Taille d'hiver", wait: ATTENTE_SERVEUR

    # La pastille de l'assignée : les initiales du NOM COMPLET (« MV »), et le
    # nom court « Prénom I. » — jamais « MA », qui ne désigne personne.
    # « Marie-Claire B. » et non « V. » : `prenom_initiale` prend l'initiale du
    # DERNIER mot, règle inchangée depuis la parité Basecamp « Cheryl W. ».
    pastille = find("[data-testid=todo-line-assignee]", match: :first, wait: ATTENTE_SERVEUR)
    assert_match(/Marie-Claire B\./, pastille.text)
    assert_equal "MV", pastille.find("span", text: /\A[A-Z]{2}\z/, match: :first).text

    # Le `title` de l'avatar — le point de propagation du nom dans toute l'app.
    titres = page.evaluate_script("Array.from(document.querySelectorAll('[title]')).map(n => n.title)")
    assert_includes titres, "Marie-Claire", "le prénom, à côté de l'avatar"
    assert_not_includes titres, "Marie-Claire Van den Berg"

    capture "ecran-avatars-desktop"
  end

  test "« Mon compte » présente Prénom et Nom, et les enregistre" do
    visit account_path
    assert_selector "[data-testid=account-first-name]", wait: ATTENTE_SERVEUR

    assert_equal "Michael", find("[data-testid=account-first-name]").value
    assert_equal "Brasseur", find("[data-testid=account-last-name]").value
    assert_text "Prénom"
    assert_text "Nom"
    capture "mon-compte-desktop"

    js_fill "user_last_name", "Brasseur-Dupont"
    js_click "[data-testid=account-profile-submit]"

    assert_selector "[data-testid=account-last-name][value='Brasseur-Dupont']", wait: ATTENTE_SERVEUR
    assert_equal [ "Michael", "Brasseur-Dupont" ], [ @moi.reload.first_name, @moi.last_name ]
  end
end
