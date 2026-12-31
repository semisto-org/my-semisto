require "application_system_test_case"

# #1030 — les DEUX SÉLECTEURS PARTAGÉS de la barre de « Toute l'activité »,
# conduits au navigateur. Le banc d'intégration prouve ce que le serveur rend (le
# `<select>` groupé, les couleurs, le repli sans JS) ; ici on prouve ce que le
# JavaScript en fait : la recherche au clavier, la pastille de pôle sur la ligne
# choisie, la sélection unique de la personne, et le fait que choisir FILTRE
# vraiment — un sélecteur qui n'envoie rien serait un joli menu inutile.
class ActivityFiltersSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @other_one = users(:two)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @user.memberships.where.not(hub_id: @hub.id).delete_all
    @user.update!(full_name: "Michael Brasseur")
    @other_one.update!(full_name: "Anne Dupont")
    Membership.find_or_create_by!(user: @other_one, hub: @hub) { |m| m.role = "member" }
    @hub.ensure_default_poles!

    @nursery = projet("Pépinière-école", pole: "nursery")
    @cursus = projet("Cursus 2026-2027", pole: "academy")
    [ @nursery, @cursus ].each { |p| p.project_memberships.find_or_create_by!(user: @other_one) }

    evenement(@nursery, "Rempoter les jeunes plants", @user)
    evenement(@cursus, "Inscriptions ouvertes", @other_one)
  end

  test "le sélecteur de projet cherche sans accents, montre la couleur du pôle, et filtre" do
    sign_in_as @user
    visit activity_feed_path
    assert_selector "[data-testid=activity-project-button]", wait: SERVER_WAIT

    # Le <select> natif est bien remplacé — mais toujours là, c'est lui qui part.
    assert_selector "[data-testid=activity-project-select]", visible: :all
    assert_equal I18n.t("ui.activity_all_projects"),
      find("[data-testid=activity-project-label]", visible: :all).text

    js_click "[data-testid=activity-project-button]"
    assert_selector "[data-testid=activity-project-list]"

    # Le groupement par pôle vient du serveur et se lit dans la liste.
    assert_selector "[data-testid=activity-project-list]", text: @hub.poles.find_by(canonical_key: "nursery").label

    # « pepiniere » sans accent doit trouver « Pépinière-école ».
    js_fill "prf-activity-project-search", "pepiniere"
    visible = page.evaluate_script(<<~JS)
      Array.from(document.querySelectorAll('[data-testid=activity-project-list] [data-value]'))
           .filter((r) => !r.hidden).map((r) => r.textContent.trim())
    JS
    assert_equal [ "Pépinière-école" ], visible,
      "la recherche replie les accents — sinon elle est un piège pour qui tape vite"

    # La ligne porte la pastille de son pôle, à la couleur du pôle.
    color = page.evaluate_script(<<~JS)
      (() => {
        const r = Array.from(document.querySelectorAll('[data-testid=activity-project-list] [data-value]'))
                       .find((r) => !r.hidden)
        return getComputedStyle(r.querySelector('span')).backgroundColor
      })()
    JS
    assert_equal rgb(DashboardHelper::POLE_HEX["nursery"]), color

    # Choisir filtre POUR DE VRAI : le formulaire part au changement.
    js_click "[data-testid=activity-project-list] [data-value='#{@nursery.id}']"
    assert_text "Rempoter les jeunes plants"
    assert_no_text "Inscriptions ouvertes"
    assert_equal @nursery.id.to_s, page.evaluate_script("new URL(window.location).searchParams.get('project_id')")

    # Et le bouton refermé garde la pastille : sinon la couleur ne dirait le pôle
    # que dans la liste ouverte, c'est-à-dire jamais.
    background = page.evaluate_script(
      "getComputedStyle(document.querySelector('[data-testid=activity-project-dot]')).backgroundColor"
    )
    assert_equal rgb(DashboardHelper::POLE_HEX["nursery"]), background
  end

  test "le filtre par personne ne garde qu'un nom, et la croix efface tout" do
    sign_in_as @user
    visit activity_feed_path
    assert_selector "[data-testid=activity-person-input]", wait: SERVER_WAIT

    find("[data-testid=activity-person-input]").click
    js_fill "pf-activity-person-input", "anne"
    assert_selector "[data-testid=activity-person-list] [role=option]", text: "Anne"
    find("[data-testid=activity-person-list] [role=option]", text: "Anne").click

    assert_text "Inscriptions ouvertes"
    assert_no_text "Rempoter les jeunes plants"
    assert_equal @other_one.id.to_s, page.evaluate_script("new URL(window.location).searchParams.get('person_id')")

    # SÉLECTION UNIQUE : un seul jeton, quoi qu'on choisisse ensuite.
    assert_selector "[data-testid=activity-person-token]", count: 1
    find("[data-testid=activity-person-input]").click
    js_fill "pf-activity-person-input", "michael"
    find("[data-testid=activity-person-list] [role=option]", text: "Michael").click
    assert_text "Rempoter les jeunes plants"
    # Choisir quelqu'un d'autre REMPLACE : deux jetons enverraient deux valeurs
    # pour un paramètre qui n'en attend qu'une, et la dernière gagnerait en silence.
    assert_selector "[data-testid=activity-person-token]", count: 1

    # La croix d'effacement remet le fil entier.
    js_click "[data-testid=activity-clear-filters]"
    assert_text "Inscriptions ouvertes"
    assert_text "Rempoter les jeunes plants"
    assert_no_selector "[data-testid=activity-clear-filters]"
  end

  private

  def rgb(hex)
    r, g, b = hex.delete_prefix("#").scan(/../).map { |c| c.to_i(16) }
    "rgb(#{r}, #{g}, #{b})"
  end

  def projet(name, pole: nil)
    p = Project.create!(hub: @hub, name: name, kind: "circle", creator: @user,
                        pole: (@hub.poles.find_by(canonical_key: pole) if pole))
    p.project_memberships.find_or_create_by!(user: @user)
    p
  end

  def evenement(project, title, actor)
    board = (@boards ||= {})[project.id] ||=
      project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    Recording.compose!(bucket: project, creator: actor, parent: board, recordable: Message.new, title: title)
             .record_event!(actor: actor, action: "created")
  end
end
