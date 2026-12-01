require "test_helper"

# Recettes ATTENDUES d'Academio — Σ tarif des inscrits + Σ prix figé des packs sélectionnés.
# Les inscrits annulés / en liste d'attente sont exclus (numérateur cohérent).
#
# Passe UX/CDO 2026-07-14 — LE « VOLET FINANCIER » DU REPORTING EST DÉMANTELÉ. C'était un
# troisième tableau financier (avec ses propres KPI), en plus du Bilan, sur les mêmes
# activités. Les FORMULES ne changent pas — leur SURFACE change :
#   • le montant attendu devient une COLONNE de l'écran Remplissage (le montant attendu EST
#     le remplissage exprimé en euros : la même donnée, pas une section à part) ;
#   • l'écart attendu − encaissé fait naître le « RESTE À ENCAISSER » au Bilan — qui n'a pas
#     payé. C'est l'information la plus actionnable d'Academio, et elle n'existait nulle part.
# Ces tests épinglent les mêmes formules, sur les nouvelles surfaces.
class AcademioReportingFinancialsWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)

    @activity = build_activity("Formation packs")
    cat_full = compose_category(@activity, "Plein", price_cents: 25000)
    cat_red  = compose_category(@activity, "Réduit", price_cents: 15000)

    @alice = compose_participant(@activity, "Alice", "D", category: cat_full, status: "registered")
    @bob   = compose_participant(@activity, "Bob", "M", category: cat_red, status: "confirmed")
    @carl  = compose_participant(@activity, "Carl", "A", category: cat_full, status: "cancelled")

    @pack = compose_pack(@activity, "Pack duo", 30000)
    # Alice (inscrite) prend le pack → recette pack comptée. Carl (annulé) aussi → EXCLU.
    @alice.recordable.registration_packs.create!(training_pack: @pack.recordable)
    @carl.recordable.registration_packs.create!(training_pack: @pack.recordable)
  end

  # Refonte, étape 6 (2026-10-17) — l'attendu a quitté le Remplissage : tout
  # l'argent d'Academy vit dans Argent (encaissé, attendu, en retard).
  test "le Remplissage ne porte plus d'argent, il renvoie vers Argent" do
    get academio_reporting_path
    assert_response :success
    assert_select "[data-testid=reporting-expected-revenue]", count: 0
    assert_select "[data-testid=reporting-total-expected_revenue]", count: 0
    assert_select "[data-testid=reporting-money-link][href=?]", academio_finances_path
    assert_no_match "700,00", response.body
  end

  # La formule ne change pas, sa surface oui : 250 (Alice) + 150 (Bob) + 300 (pack
  # d'Alice) = 700 € attendus ; Carl (annulé) et son pack sont exclus.
  test "Argent dit l'attendu : individuel + packs, annulés exclus" do
    get academio_finances_path
    assert_response :success
    assert_select "[data-testid=money-upcoming]", text: /700,00/
  end

  # Une activité ANNULÉE se voit encore au Remplissage (badge « Annulée »).
  test "une activité annulée est signalée au Remplissage" do
    @activity.update!(academy_status: "cancelled")

    get academio_reporting_path
    assert_response :success
    assert_select "[data-testid=reporting-row][data-cancelled=true]", count: 1 do
      assert_select "[data-testid=reporting-cancelled-badge]", text: "Annulée"
    end
  end

  test "le « Volet financier » du Reporting n'existe plus (il doublonnait le Bilan)" do
    get academio_reporting_path
    assert_response :success
    assert_select "[data-testid=reporting-financials]", count: 0
    assert_select "[data-testid=reporting-pack-table]", count: 0
  end

  test "le Bilan fait apparaître le RESTE À ENCAISSER — attendu moins encaissé" do
    get academio_finances_path
    assert_response :success
    # 700 € engagés, 0 € encaissé (aucun Payment `paid`) ⇒ 700 € restent à encaisser.
    assert_select "[data-testid=finances-outstanding]"
    assert_select "[data-testid=outstanding-total]", text: /700,00/
    assert_select "[data-testid=outstanding-row]", count: 1
    assert_match "Formation packs", response.body
  end

  # Anti-régression. Le reste à encaisser NE DOIT PAS rouvrir les tableaux du Bilan : ils ne
  # se remplissent que si de l'argent a VRAIMENT circulé. Sinon on retombe sur les soixante
  # cellules à « 0,00 € » qui simulent de la donnée — le défaut d'origine de cet écran.
  test "un reste à encaisser n'exhume pas les tableaux de zéros du Bilan" do
    get academio_finances_path
    assert_response :success
    assert_select "[data-testid=finances-outstanding]"     # 700 € restent dus…
    assert_select "[data-testid=finances-by-type]", count: 0     # …mais rien n'a circulé :
    assert_select "[data-testid=finances-by-activity]", count: 0 # pas de tableaux vides.
  end

  test "ce qui est encaissé sort du reste à encaisser" do
    # Alice règle 250 € : il ne reste que 450 € à encaisser.
    Payment.create!(participant: @alice.recordable, amount_cents: 25000, status: "paid")

    get academio_finances_path
    assert_response :success
    assert_select "[data-testid=outstanding-total]", text: /450,00/
  end

  test "isolation hub : les recettes d'un autre hub n'entrent pas dans l'attendu" do
    other_hub = hubs(:catalunya)
    act = Project.create!(hub: other_hub, name: "Autre", kind: "academy", creator: @user)
    list = act.install_tool!(kind: "participant_list", name: "P", creator: @user).root_recording
    cat = Recording.compose!(bucket: act, creator: @user, parent: list,
                             recordable: ParticipantCategory.new(label: "X", price_cents: 99900), title: "X")
    contact = other_hub.contacts.create!(kind: "person", first_name: "Z", email: "z-fin@ex.org")
    Recording.compose!(bucket: act, creator: @user, parent: list,
                       recordable: Participant.new(contact: contact, participant_category: cat.recordable, status: "registered", source: "manual"), title: "Z")

    get academio_finances_path # sur wallonie
    assert_response :success
    # Le reste à encaisser reste 700 € : les 999 € de l'autre hub n'apparaissent pas.
    assert_select "[data-testid=outstanding-total]", text: /700,00/
  end

  private

  def build_activity(name)
    activity = Project.create!(hub: @hub, name: name, kind: "academy", creator: @user)
    activity.project_memberships.create!(user: @user)
    activity.instance_variable_set(:@_list, activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording)
    activity
  end

  def list_of(activity) = activity.instance_variable_get(:@_list)

  def compose_category(activity, label, price_cents:)
    Recording.compose!(bucket: activity, creator: @user, parent: list_of(activity),
                       recordable: ParticipantCategory.new(label: label, price_cents: price_cents), title: label)
  end

  def compose_participant(activity, first, last, category:, status:)
    contact = Contact.create!(hub: @hub, kind: "person", first_name: first, last_name: last)
    Recording.compose!(bucket: activity, creator: @user, parent: list_of(activity),
                       recordable: Participant.new(contact: contact, participant_category: category.recordable, status: status, source: "manual"),
                       title: contact.display_name)
  end

  def compose_pack(activity, name, price_cents)
    Recording.compose!(bucket: activity, creator: @user, parent: list_of(activity),
                       recordable: TrainingPack.new(name: name, price_cents: price_cents), title: name)
  end
end
