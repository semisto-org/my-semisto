require "test_helper"

# ISC-1567/1568 — les « Liens utiles » d'un type de réunion se gèrent dans les
# Réglages du hub : admins seulement, isolation stricte, ajout, correction,
# suppression confirmée, ordre.
class HubSettingsMeetingTypeLinksTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:one)
    @membre = users(:two)
    @hub = hubs(:wallonie)
    @type = @hub.meeting_types.create!(name: "Design Morning", description: "le mardi")
    @autre_hub_type = hubs(:catalunya).meeting_types.create!(name: "Mañana")
  end

  def connecter(user, hub = @hub)
    sign_in_as user
    post switch_hub_path(hub)
  end

  test "la tuile du tableau de bord mène à la liste des types du hub, avec leur compte de liens" do
    @type.links.create!(label: "Dossier", url: "https://drive.google.com/x")
    @hub.meeting_types.create!(name: "Semisto Day")
    connecter @admin

    get hub_settings_root_path
    assert_select "[data-testid=hub-settings-meeting-types-link][href=?]", "/app/hub/reglages/types-reunion"

    get hub_settings_meeting_types_path
    assert_response :success
    lignes = css_select("[data-testid=meeting-types-admin-row]").map { |n| n.text.squish }
    assert_equal 2, lignes.size, "les types de CE hub seulement"
    assert_match(/Design Morning.*1 lien/, lignes.first)
    assert_match(/Semisto Day.*Aucun lien/, lignes.last)
    assert_no_match(/Mañana/, response.body)
  end

  test "sans type, l'écran le dit et offre de créer le premier" do
    @type.destroy!
    connecter @admin
    get hub_settings_meeting_types_path
    assert_select "[data-testid=meeting-types-admin-empty]"
    assert_select "[data-testid=meeting-type-new] form"
  end

  test "un membre non admin est refusé partout" do
    lien = @type.links.create!(label: "Dossier", url: "/projects/1")
    connecter @membre

    get hub_settings_meeting_types_path
    assert_redirected_to root_path
    get hub_settings_meeting_type_path(@type)
    assert_redirected_to root_path
    assert_no_difference -> { MeetingTypeLink.count } do
      post hub_settings_meeting_type_links_path(@type), params: { meeting_type_link: { label: "X", url: "/x" } }
    end
    assert_redirected_to root_path
    patch hub_settings_meeting_type_link_path(@type, lien), params: { meeting_type_link: { label: "Piraté" } }
    delete hub_settings_meeting_type_link_path(@type, lien)
    assert_equal "Dossier", lien.reload.label
  end

  test "un type d'un autre hub est un 404, en lecture comme en écriture" do
    lien_etranger = @autre_hub_type.links.create!(label: "Carpeta", url: "/x")
    connecter @admin

    get hub_settings_meeting_type_path(@autre_hub_type)
    assert_response :not_found
    post hub_settings_meeting_type_links_path(@autre_hub_type), params: { meeting_type_link: { label: "X", url: "/x" } }
    assert_response :not_found
    # Le lien d'un autre hub, glissé sous un type d'ICI : 404 aussi.
    delete hub_settings_meeting_type_link_path(@type, lien_etranger)
    assert_response :not_found
    patch move_hub_settings_meeting_type_link_path(@type, lien_etranger), params: { direction: "up" }
    assert_response :not_found
    assert MeetingTypeLink.exists?(lien_etranger.id)
  end

  test "ajouter, corriger, retirer — et la suppression demande confirmation" do
    connecter @admin

    get hub_settings_meeting_type_path(@type)
    assert_select "[data-testid=meeting-type-links-admin-empty]"

    post hub_settings_meeting_type_links_path(@type),
         params: { meeting_type_link: { label: "Dossier partagé", url: "https://drive.google.com/drive/abc" } }
    assert_redirected_to hub_settings_meeting_type_path(@type)
    lien = @type.links.last
    assert_equal "Dossier partagé", lien.label

    follow_redirect!
    assert_select "[data-testid=meeting-type-link-admin-row]", count: 1
    assert_select "[data-testid=meeting-type-link-kind]", text: "externe"
    assert_select "form[data-turbo-confirm*=?] [data-testid=meeting-type-link-delete]", "Dossier partagé"

    get hub_settings_meeting_type_path(@type, edit: lien.id)
    assert_select "[data-testid=meeting-type-link-admin-row] [data-testid=meeting-type-link-form]"

    patch hub_settings_meeting_type_link_path(@type, lien), params: { meeting_type_link: { label: "Tableau de suivi", url: "/projects/12" } }
    assert_redirected_to hub_settings_meeting_type_path(@type)
    assert_equal [ "Tableau de suivi", "/projects/12" ], [ lien.reload.label, lien.url ]

    assert_difference -> { MeetingTypeLink.count }, -1 do
      delete hub_settings_meeting_type_link_path(@type, lien)
    end
    assert_redirected_to hub_settings_meeting_type_path(@type)
  end

  test "une adresse refusée revient sur la page, avec son message et la saisie" do
    connecter @admin

    assert_no_difference -> { MeetingTypeLink.count } do
      post hub_settings_meeting_type_links_path(@type),
           params: { meeting_type_link: { label: "Piège", url: "javascript:alert(1)" } }
    end
    assert_response :unprocessable_entity
    assert_select "[data-testid=meeting-type-link-new] [data-testid=meeting-type-link-errors]", text: /http/
    assert_select "[data-testid=meeting-type-link-new] input[value=?]", "javascript:alert(1)"

    lien = @type.links.create!(label: "Bon", url: "/a")
    patch hub_settings_meeting_type_link_path(@type, lien), params: { meeting_type_link: { url: "//evil.example" } }
    assert_response :unprocessable_entity
    assert_select "[data-testid=meeting-type-link-admin-row] [data-testid=meeting-type-link-errors]"
    assert_equal "/a", lien.reload.url
  end

  test "monter et descendre réordonnent la liste" do
    a = @type.links.create!(label: "A", url: "/a")
    b = @type.links.create!(label: "B", url: "/b")
    connecter @admin

    patch move_hub_settings_meeting_type_link_path(@type, b), params: { direction: "up" }
    assert_redirected_to hub_settings_meeting_type_path(@type)
    assert_equal %w[B A], @type.links.reload.map(&:label)

    follow_redirect!
    labels = css_select("[data-testid=meeting-type-link-admin-row] [data-testid=meeting-type-link]").map { |n| n.text.squish }
    assert_equal %w[B A], labels
    # Aux bouts, le bouton est désactivé : le premier ne monte pas.
    assert_select "[data-link-id='#{b.id}'] button[data-testid=meeting-type-link-up][disabled]"
    assert_select "[data-link-id='#{a.id}'] button[data-testid=meeting-type-link-down][disabled]"
  end

  test "Michael, 2026-11-27 — l'appel à sujets J-7 se règle sur le type, éteint par défaut" do
    connecter @admin
    get hub_settings_meeting_type_path(@type)
    assert_response :success
    assert_select "[data-testid=meeting-type-topics-call]", text: /Préparation de la réunion/
    assert_select "input[type=checkbox][data-testid=meeting-type-topics-call-toggle]:not([checked])"

    patch hub_settings_meeting_type_path(@type), params: { meeting_type: { topics_call_enabled: "1" } }
    assert_redirected_to hub_settings_meeting_type_path(@type)
    assert @type.reload.topics_call_enabled

    get hub_settings_meeting_types_path
    assert_select "[data-testid=meeting-types-admin-topics-call]", text: /Appel à sujets/

    patch hub_settings_meeting_type_path(@type), params: { meeting_type: { topics_call_enabled: "0" } }
    assert_not @type.reload.topics_call_enabled
  end

  test "Michael, 2026-11-27 — le rappel J-5 aux organisateurs se règle aussi sur le type, éteint par défaut" do
    connecter @admin
    get hub_settings_meeting_type_path(@type)
    assert_select "input[type=checkbox][data-testid=meeting-type-organizer-reminder-toggle]:not([checked])"

    patch hub_settings_meeting_type_path(@type), params: { meeting_type: { organizer_reminder_enabled: "1", topics_call_enabled: "0" } }
    assert @type.reload.organizer_reminder_enabled
    assert_not @type.topics_call_enabled

    get hub_settings_meeting_types_path
    assert_select "[data-testid=meeting-types-admin-organizer-reminder]", text: /Rappel organisateurs/
  end

  test "le réglage du type : un membre est refusé, un type d'un autre hub est un 404" do
    connecter @membre
    patch hub_settings_meeting_type_path(@type), params: { meeting_type: { topics_call_enabled: "1" } }
    assert_redirected_to root_path
    assert_not @type.reload.topics_call_enabled

    connecter @admin
    patch hub_settings_meeting_type_path(@autre_hub_type), params: { meeting_type: { topics_call_enabled: "1" } }
    assert_response :not_found
    assert_not @autre_hub_type.reload.topics_call_enabled
  end
end
