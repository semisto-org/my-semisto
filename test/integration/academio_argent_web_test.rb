require "test_helper"

# Refonte, étape 6 (2026-10-16) — la rubrique « Argent » d'Academy (l'ex-Bilan) :
# en tête encaissé · attendu · en retard, et le retard par session
# (Academio::LatePayments).
class AcademioArgentWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)
  end

  test "l'onglet Reporting › Finances ; encaissé, attendu et en retard se lisent en tête" do
    # Session à venir : un acompte payé (attendu = le solde), un acompte absent depuis 3 jours (en retard).
    futur = session!("Focus — novembre", starts_on: 20.days.from_now.to_date)
    paye = inscrire!(futur, "Anne", price: 9000)
    paye.payments.create!(amount_cents: 3000, status: "paid", kind: "deposit")
    travel_to(3.days.ago) { inscrire!(futur, "Paul", price: 9000) }
    # Une inscription de l'heure : sa place est encore tenue, son acompte pas encore en retard.
    inscrire!(futur, "Sofia", price: 9000)

    # Session commencée : le solde restant est en retard.
    passe = session!("Taille — octobre", starts_on: 2.days.ago.to_date)
    solde = inscrire!(passe, "Lucas", price: 5000)
    solde.payments.create!(amount_cents: 2000, status: "paid", kind: "deposit")

    get academio_finances_path
    assert_response :success
    assert_select "[data-testid=academio-tab-reporting][aria-current=page]", text: /Reporting/
    assert_select "[data-testid=academio-subtab-finances][aria-current=page]", text: "Finances"
    assert_select "[data-testid=money-paid]", text: /50,00/
    # Attendu : 60 € (solde d'Anne) + 90 € (Sofia, place encore tenue).
    assert_select "[data-testid=money-upcoming]", text: /150,00/
    # En retard : 90 € (acompte de Paul) + 30 € (solde de Lucas).
    assert_select "[data-testid=money-late]", text: /120,00/
    assert_select "[data-testid=money-late]", text: /2 personnes à relancer/
    assert_select "[data-testid=outstanding-late]", 2
    rows = css_select("[data-testid=outstanding-row]").map(&:text)
    assert_match(/Focus/, rows.first, "la session au plus gros retard vient en tête")
  end

  test "rien en retard : la tuile le dit" do
    futur = session!("Focus — novembre", starts_on: 20.days.from_now.to_date)
    inscrire!(futur, "Anne", price: 9000).payments.create!(amount_cents: 9000, status: "paid", kind: "full")

    get academio_finances_path
    assert_select "[data-testid=money-late]", text: /Rien en retard/
    assert_select "[data-testid=outstanding-late]", 0
  end

  # 2026-10-21 — une session annulée, acomptes remboursés : ni attendu, ni
  # retard, ni ligne « reste à encaisser ».
  test "une session annulée n'attend rien et n'est jamais en retard" do
    annulee = session!("Cursus — annulé", starts_on: 5.days.ago.to_date)
    anne = inscrire!(annulee, "Anne", price: 360_000)
    anne.payments.create!(amount_cents: 35_000, status: "refunded", kind: "deposit", refunded_at: Time.current)
    inscrire!(annulee, "Paul", price: 360_000)
    annulee.update!(academy_status: "cancelled")

    get academio_finances_path
    assert_response :success
    assert_select "[data-testid=money-late]", text: /Rien en retard/
    assert_select "[data-testid=outstanding-row]", 0
    report = Academio::FinancialReport.new(@hub)
    assert_equal 0, report.totals[:expected_cents]
    assert_equal 0, report.money_status[:upcoming_cents]
  end

  test "dans une session annulée, l'inscription ne doit rien et ne se relance pas" do
    annulee = session!("Cursus — annulé", starts_on: 20.days.from_now.to_date)
    paul = travel_to(3.days.ago) { inscrire!(annulee, "Paul", price: 360_000) }
    assert paul.awaiting_deposit?
    annulee.update!(academy_status: "cancelled")
    paul = Participant.find(paul.id)

    assert_equal 0, paul.expected_cents
    assert_equal 360_000, paul.tariff_cents
    assert_not paul.awaiting_deposit?
    assert_nil paul.create_balance_payment!
    assert_equal :nothing_to_remind, paul.remind_deposit!

    get participant_list_path(annulee.training_root)
    assert_response :success
    assert_select "[data-testid=summary-outstanding]", text: "–"
    assert_match(/rien à encaisser/, response.body)
    assert_select "[data-testid=participant-row]", text: /Activité annulée/
  end

  private

  def session!(name, starts_on:)
    project = Project.create!(hub: @hub, name: name, kind: "academy", creator: @user, starts_on: starts_on, ends_on: starts_on)
    project.project_memberships.create!(user: @user)
    project.participant_list_root(creator: @user)
    project
  end

  def inscrire!(project, prenom, price:)
    list = project.training_root
    category = Recording.compose!(bucket: project, creator: @user, parent: list,
                                  recordable: ParticipantCategory.new(label: "Adulte #{prenom}", price_cents: price)).recordable
    contact = @hub.contacts.create!(kind: "person", first_name: prenom, last_name: "Test")
    Recording.compose!(bucket: project, creator: @user, parent: list,
                       recordable: Participant.new(contact: contact, participant_category: category, status: "registered", source: "manual"),
                       title: contact.display_name).recordable
  end
end
