require "application_system_test_case"

# Les fils de discussion (#1444) au navigateur, sur ordinateur et sur
# téléphone : « Répondre dans le fil » ouvre le panneau, la case « Envoyer aussi
# dans le canal » est cochée par défaut, la réponse arrive dans le fil et dans
# le flux, le compteur sous la racine bouge ; décochée, elle reste dans le fil.
class FilsDeDiscussionSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @user.memberships.where.not(hub_id: @hub.id).delete_all
    @ami = User.create!(email_address: "ami-fil@terranova.test", password: "password-ami-1234", full_name: "Ami Dupont")
    Membership.create!(user: @ami, hub: @hub, role: "member")
    projet = Project.create!(hub: @hub, name: "Verger Dupont", kind: "circle", creator: @user)
    projet.project_memberships.find_or_create_by!(user: @user)
    projet.project_memberships.find_or_create_by!(user: @ami)
    outil = projet.tools.find_by(kind: "campfire") || projet.install_tool!(kind: "campfire", name: "Chat", creator: @user)
    @salon = outil.root_recording
    @racine = @salon.recordable.lines.create!(creator: @ami, body: "On plante les poiriers quand ?")
  end

  test "répondre dans un fil, aussi dans le canal puis seulement dans le fil" do
    sign_in_as @user
    visit messagerie_salon_path(@salon)
    assert_selector "#campfire_line_#{@racine.id}", wait: ATTENTE_SERVEUR
    # Le ··· ne se découvre qu'au survol : on l'ouvre comme le fait le clavier.
    page.execute_script("document.querySelector(`#campfire_line_#{@racine.id} [data-testid=campfire-line-menu]`).open = true")
    find("#campfire_line_#{@racine.id} [data-testid=campfire-line-thread]").click

    assert_selector "[data-testid=fil-panneau]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=fil-racine]", text: "On plante les poiriers quand ?"
    assert find("[data-testid=fil-aussi-dans-le-canal] input[type=checkbox]").checked?

    # Les contrôles du fil sont SOUS le champ : le texte prend toute la largeur,
    # sans la réserve de droite du composer du canal (Michael, 2026-10-27).
    reserve = page.evaluate_script(<<~JS)
      parseFloat(getComputedStyle(document.querySelector("[data-testid=fil-composer] .lexxy-editor__content")).paddingRight)
    JS
    assert_operator reserve, :<=, 16, "le texte du fil doit occuper toute la largeur du champ"

    saisir_dans_lediteur!("[data-testid=fil-composer] lexxy-editor", "Jeudi matin")
    find("[data-testid=fil-send]").click
    assert_selector "#fil_reponses_#{@racine.id} [data-testid=campfire-line]", text: "Jeudi matin", wait: ATTENTE_SERVEUR
    assert_selector "#campfire_lines [data-testid=fil-mention]", wait: ATTENTE_SERVEUR
    assert_selector "#campfire_line_#{@racine.id} [data-testid=fil-resume]", text: "1 réponse", wait: ATTENTE_SERVEUR
    screenshot_responsive("messagerie-fil")

    saisir_dans_lediteur!("[data-testid=fil-composer] lexxy-editor", "Rien que pour le fil")
    find("[data-testid=fil-aussi-dans-le-canal] input[type=checkbox]").uncheck
    find("[data-testid=fil-send]").click
    assert_selector "#fil_reponses_#{@racine.id}", text: "Rien que pour le fil", wait: ATTENTE_SERVEUR
    assert_selector "#campfire_line_#{@racine.id} [data-testid=fil-resume]", text: "2 réponses", wait: ATTENTE_SERVEUR
    assert_no_selector "#campfire_lines", text: "Rien que pour le fil"

    find("[data-testid=fil-fermer]").click
    assert_no_selector "[data-testid=fil-panneau]", wait: ATTENTE_SERVEUR
  end

  test "sur téléphone, le fil prend la place du canal ; la vue Fils mène au fil" do
    @salon.recordable.lines.create!(creator: @user, body: "Jeudi ?", thread_parent: @racine)
    @salon.recordable.lines.create!(creator: @ami, body: "Oui, 9 h", thread_parent: @racine)
    sign_in_as @user
    visit messagerie_fils_path
    assert_selector "[data-testid=messagerie-fil]", count: 1, wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=messagerie-fil-non-lus]", text: "1"
    screenshot_responsive("messagerie-vue-fils")

    en_mobile do
      find("[data-testid=messagerie-fil]").click
      assert_selector "[data-testid=fil-panneau]", wait: ATTENTE_SERVEUR
      assert_no_selector "[data-testid=messagerie-entete]", text: "Verger Dupont"
      assert_selector "#fil_reponses_#{@racine.id} [data-testid=campfire-line]", count: 2
      find("[data-testid=fil-fermer]").click
      assert_selector "[data-testid=messagerie-entete]", text: "Verger Dupont", wait: ATTENTE_SERVEUR
    end
  end
end
