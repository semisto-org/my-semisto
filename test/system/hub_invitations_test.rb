require "application_system_test_case"

# #812 — inviter plusieurs personnes au navigateur. Le « + » clone une rangée :
# c'est le contrôleur Stimulus qui le fait, et aucun test d'intégration ne peut
# le prouver. Source de la capture jointe à la PR.
class HubInvitationsTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @user.update!(full_name: "Michael Brasseur")
    @hub = @user.memberships.order(:created_at, :id).first.hub
    Membership.find_by(user: @user, hub: @hub).update!(role: "admin")
    @projet = Project.create!(hub: @hub, name: "Verger nord", kind: "circle", creator: @user)
    sign_in_as @user
  end

  test "inviter deux personnes d'un coup, avec un mot, puis les mettre dans un projet" do
    visit hub_settings_people_path

    js_fill "invitees_0_first_name", "Anne"
    js_fill "invitees_0_last_name", "Dubois"
    js_fill "invitees_0_email", "anne@example.com"

    js_click "[data-testid=invitee-add]"
    assert_selector "[data-invitee-row]", count: 2, wait: ATTENTE_SERVEUR

    # La deuxième rangée est celle qui vient d'être clonée.
    rangees = all("[data-invitee-row]")
    within rangees.last do
      page.execute_script("arguments[0].value = 'Luc'", find("[data-testid=invitee-first-name]"))
      page.execute_script("arguments[0].value = 'Martin'", find("[data-testid=invitee-last-name]"))
      page.execute_script("arguments[0].value = 'luc@example.com'", find("[data-testid=invitee-email]"))
    end

    js_fill "note", "On se voit lundi aux 4 Sources pour la mise en route."
    screenshot_fullpage("812-inviter-plusieurs")
    js_submit "[data-testid=invite-form] input[type=submit]"

    # L'étape « dans quels projets ? » enchaîne.
    assert_selector "[data-testid=invite-assign-form]"
    assert_text "Verger nord"
    assert User.exists?(email_address: "anne@example.com")
    assert User.exists?(email_address: "luc@example.com")

    # #1350 — c'est `js_click` : même `find`, même `.click()` scripté, et le socle
    # y ajoute la reprise sur nœud périmé (#1344) et le garde de hit-testing.
    js_click "[data-testid=invite-assign-project] input[type=checkbox]", match: :first
    js_submit "[data-testid=invite-assign-submit]"

  # `assert_selector "h1"` sans texte ne prouvait rien : un `<h1>` existe sur
  # presque toutes les pages, y compris celle d'où l'on vient. L'attente passait
  # instantanément et le `reload` lisait la base avant que l'affectation ait
  # atterri — la famille relevée en #955/#956/#958.
  attendre_en_base!("l'affectation au projet n'a pas atterri") do
    @projet.reload.members.map(&:email_address).include?("anne@example.com")
  end
  assert_includes @projet.members.map(&:email_address), "anne@example.com"
    assert_includes @projet.members.map(&:email_address), "luc@example.com"
  end
end
