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

  # 2026-10-21 — une session annulée, acomptes remboursés : ni attendu, ni
  # retard, ni ligne « reste à encaisser ».
  test "une session annulée n'attend rien et n'est jamais en retard" do
    cancelled = session!("Cursus — annulé", starts_on: 5.days.ago.to_date)
    anne = inscrire!(cancelled, "Anne", price: 360_000)
    anne.payments.create!(amount_cents: 35_000, status: "refunded", kind: "deposit", refunded_at: Time.current)
    inscrire!(cancelled, "Paul", price: 360_000)
    cancelled.update!(academy_status: "cancelled")

    report = Academio::FinancialReport.new(@hub)
    assert_equal 0, report.totals[:expected_cents]
    assert_equal 0, report.money_status[:upcoming_cents]
    assert_equal 0, report.money_status[:late_cents]
    assert_empty report.outstanding_rows
  end

  test "dans une session annulée, l'inscription ne doit rien et ne se relance pas" do
    cancelled = session!("Cursus — annulé", starts_on: 20.days.from_now.to_date)
    paul = travel_to(3.days.ago) { inscrire!(cancelled, "Paul", price: 360_000) }
    assert paul.awaiting_deposit?
    cancelled.update!(academy_status: "cancelled")
    paul = Participant.find(paul.id)

    assert_equal 0, paul.expected_cents
    assert_equal 360_000, paul.tariff_cents
    assert_not paul.awaiting_deposit?
    assert_nil paul.create_balance_payment!
    assert_equal :nothing_to_remind, paul.remind_deposit!

    # La page de la session vit dans l'app React : l'adresse v1 y mène.
    get participant_list_path(cancelled.training_root)
    assert_redirected_to "/app/academy/sessions/#{cancelled.training_root.id}"
  end

  private

  def session!(name, starts_on:)
    project = Project.create!(hub: @hub, name: name, kind: "academy", creator: @user, starts_on: starts_on, ends_on: starts_on)
    project.project_memberships.create!(user: @user)
    project.participant_list_root(creator: @user)
    project
  end

  def inscrire!(project, first_name, price:)
    list = project.training_root
    category = Recording.compose!(bucket: project, creator: @user, parent: list,
                                  recordable: ParticipantCategory.new(label: "Adulte #{first_name}", price_cents: price)).recordable
    contact = @hub.contacts.create!(kind: "person", first_name: first_name, last_name: "Test")
    Recording.compose!(bucket: project, creator: @user, parent: list,
                       recordable: Participant.new(contact: contact, participant_category: category, status: "registered", source: "manual"),
                       title: contact.display_name).recordable
  end
end
