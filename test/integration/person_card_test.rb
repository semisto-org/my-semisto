require "test_helper"

# La fiche d'une personne (2026-10-06, d'après la fiche profil de Basecamp) :
# cliquer une @mention, un nom ou un avatar l'ouvre. Ici, ce que le serveur
# rend et à qui ; le panneau flottant lui-même est vérifié au banc système.
class PersonCardTest < ActionDispatch::IntegrationTest
  setup do
    @me = users(:one)
    @me.update!(first_name: "Michael", last_name: "Fiche")
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @me, hub: @hub).update!(role: "admin")
    @other_one = User.create!(email_address: "mohammad-fiche@example.org", password: "secret123!",
                          first_name: "Mohammad", last_name: "Fichier", timezone: "Brussels",
                          away_from: Date.current - 1, away_until: Date.current + 6, away_message: "En formation")
    Membership.find_or_create_by!(user: @other_one, hub: @hub)
    sign_in_as @me
    post switch_hub_path(@hub)
  end

  test "la fiche d'une autre personne : nom, rôle, heure locale, absence, ping et ses chemins" do
    get person_card_path(@other_one), xhr: true
    assert_response :success

    assert_select "[data-testid=person-card]" do
      assert_select "[data-testid=person-card-name]", text: "Mohammad Fichier"
      assert_select "[data-testid=person-card-role]", text: "Membre"
      assert_select "[data-testid=person-card-local-time]", text: /heure locale/
      assert_select "[data-testid=person-card-away]", text: /En formation/
      assert_select "form[action='#{pings_path}'] input[name='user_id'][value='#{@other_one.id}']"
      assert_select "a[data-testid=person-card-activity][href='#{person_activity_report_path(person_id: @other_one.id)}']", text: /Mohammad/
      assert_select "a[data-testid=person-card-assignments][href='#{person_assignments_report_path(person_id: @other_one.id)}']"
      assert_select "a[data-testid=person-card-files][href='#{everything_files_path(person_id: @other_one.id)}']"
      assert_select "[data-testid=person-card-self]", count: 0
    end
    assert_no_match(/<html/, response.body, "en fragment, pas de layout")
  end

  test "ma propre fiche : pas de ping, mais modifier mon profil et signaler une absence" do
    get person_card_path(@me), xhr: true
    assert_response :success
    assert_select "[data-testid=person-card-role]", text: "Admin"
    assert_select "[data-testid=person-card-ping]", count: 0
    assert_select "a[data-testid=person-card-edit][href='#{account_path}']", text: "Modifier mon profil"
    assert_select "a[data-testid=person-card-away-link][href='#{preferences_account_path(anchor: 'absence')}']", text: "Signaler une absence"
    assert_select "a[data-testid=person-card-assignments]", text: "Mes tâches"
  end

  test "sans JavaScript, le lien mène à la fiche en page" do
    get person_card_path(@other_one)
    assert_response :success
    assert_select "html [data-testid=person-card]"
  end

  test "une personne d'un autre hub n'a pas de fiche ici" do
    foreign = User.create!(email_address: "ailleurs-fiche@example.org", password: "secret123!", first_name: "Ailleurs")
    Membership.create!(user: foreign, hub: hubs(:catalunya))
    get person_card_path(foreign), xhr: true
    assert_response :not_found
  end
end
