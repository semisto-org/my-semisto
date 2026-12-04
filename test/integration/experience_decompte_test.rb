require "test_helper"

# Semisto Experience (2026-10-08) — étape 7 : la répartition datée, le
# décompte d'une session (recette HTVA, frais plafonnés sauf annulation, trois
# parts), sa clôture sur la page Bilan, le pot du projet, et le décompte que
# le formateur lit dans My Semisto.
class ExperienceDecompteTest < ActionDispatch::IntegrationTest
  include FinancioTestHelper

  setup do
    MySemisto::AuthThrottle.reset!
    travel_to Time.zone.local(2026, 9, 1, 10)
    @hub = hubs(:wallonie)
    @admin = users(:one)
    @hub.ensure_default_poles!
    @academy = @hub.poles.find_by!(canonical_key: "academy")
    @hub.contribution_rules.create!(pole: @academy, rate_percent: 50, effective_from: Date.new(2026, 10, 8))
    @garden = Project.create!(hub: @hub, name: "Jardins d'ici", kind: "circle", creator: @admin)
    @hub.experience_share_rules.create!(effective_from: Date.new(2026, 1, 1), trainer_percent: 70, pole_percent: 20,
                                        project_percent: 10, pot_project: @garden)

    type = @hub.training_types.create!(name: "Semisto Experience", experience: true)
    slot = @hub.experience_slots.create!(training_type: type, date: Date.new(2026, 10, 20), start_time: "09:30", end_time: "15:30",
                                         proposals_deadline: Date.new(2026, 10, 1))
    @contact = @hub.contacts.create!(kind: "person", first_name: "Julien", last_name: "Greffeur", email: "julien@example.com")
    @member = Member.create!(email: "julien@example.com", name: "Julien Greffeur", locale: "fr")
    MemberEnrollment.create!(member: @member, hub: @hub, status: "active", joined_on: Date.current)
    trainer = ExperienceTrainer.for_contact!(hub: @hub, contact: @contact)
    agreement = @hub.experience_agreements.create!(body: "Art.")
    @proposal = @hub.experience_proposals.new(experience_slot: slot, experience_trainer: trainer, title: "Greffer ses fruitiers",
                                              summary: "Une journée.", min_participants: 2, max_participants: 12, price_euros: "60",
                                              billing_name: "Julien Greffeur", billing_number: "BE 0123.456.789")
    @proposal.accept_agreement!(agreement)
    @proposal.save!
    @activity = @proposal.select!(by: @user = @admin)
    @activity.update!(vat_rate: 0) # une session naît à 21 % ; ici 0 % pour lire les montants ronds
    @list = @activity.participant_list_root(creator: @admin)
    travel_to Time.zone.local(2026, 10, 21, 10)
    3.times { |i| pay(enroll("P#{i}"), 6000) } # 180 € encaissés, TVA 0 %
    expense(4000) # 40 € de frais du formateur
  end

  teardown do
    travel_back
    MySemisto::AuthThrottle.reset!
  end

  def enroll(name)
    contact = @hub.contacts.create!(kind: "person", first_name: name, last_name: "Inscrite", email: "#{name.downcase}@example.com")
    Recording.compose!(bucket: @activity, creator: @admin, parent: @list,
                       recordable: Participant.new(contact: contact, status: "registered"), title: name).recordable
  end

  def pay(participant, cents) = participant.payments.create!(amount_cents: cents, kind: "full", status: "paid", paid_at: Time.current)

  def expense(cents)
    e = Expense.build_experience(proposal: @proposal, attributes: { name: "Frais", amount_excl_vat_euros: (cents / 100.0).to_s }, unplanned: false)
    e.save!
    e
  end

  test "le décompte : recette HTVA, frais remboursés, parts 70/20/10 et montant à facturer" do
    s = Experience::Statement.new(@proposal.reload)
    assert_equal 18_000, s.revenue_cents
    assert_equal 4_000, s.reimbursed_cents
    assert_equal 14_000, s.net_cents
    assert_equal [ 9_800, 2_800, 1_400 ], s.shares
    assert_equal 13_800, s.invoice_cents

    @activity.update!(vat_rate: 6)
    assert_equal 16_981, Experience::Statement.new(@proposal.reload).revenue_cents
  end

  test "les frais sont plafonnés à la recette, sauf annulation" do
    expense(20_000) # 240 € de frais pour 180 € de recette
    s = Experience::Statement.new(@proposal.reload)
    assert_equal 18_000, s.reimbursed_cents
    assert_equal 0, s.net_cents
    assert_equal 6_000, s.uncovered_expenses_cents
    assert_equal 18_000, s.invoice_cents

    @proposal.update!(cancelled_at: Time.current)
    assert_equal 24_000, Experience::Statement.new(@proposal).reimbursed_cents
  end

  test "la répartition datée : la date de la session choisit" do
    @hub.experience_share_rules.create!(effective_from: Date.new(2026, 10, 21), trainer_percent: 50, pole_percent: 30, project_percent: 20)
    assert_equal 70, Experience::Statement.new(@proposal.reload).rule.trainer_percent
    assert_not @hub.experience_share_rules.new(effective_from: Date.new(2027, 1, 1), trainer_percent: 50, pole_percent: 30, project_percent: 30).valid?
  end

  test "la page Bilan montre le décompte ; la clôture fige les trois parts, rien au pot commun, le pot du projet reçoit" do
    connecte!(@admin)
    get participant_list_finances_path(@list)
    assert_response :success
    assert_select "[data-testid=experience-statement][data-status=open]" do
      assert_select "[data-testid=experience-figure-trainer]", text: /98,00/
      assert_select "[data-testid=experience-figure-project]", text: /Jardins d'ici/
    end
    assert_select "[data-testid=training-finances-contribution]", 0

    post participant_list_finance_closing_path(@list)
    closing = ContributionClosing.find_by!(project: @activity)
    assert_equal [ 0, 2_800, 1_400, 9_800, 4_000 ],
                 [ closing.common_pot_cents, closing.pole_pot_cents, closing.project_pot_cents, closing.trainer_cents, closing.reimbursed_expenses_cents ]
    assert_equal @garden, closing.pot_project
    assert_equal 1_400, ContributionPots.project_cents(@garden)
    assert_equal [ [ @garden, 1_400 ] ], ContributionPots.new(@hub).project_pots.map { |p| [ p.project, p.cents ] }

    # Figé : un frais saisi après coup ne bouge pas la part du formateur.
    expense(1_000)
    assert_equal 9_800, Experience::Statement.new(@proposal.reload).trainer_cents

    financio_grant!(@admin)
    get "/api/v1/my/finances/poles", as: :json
    pots = JSON.parse(response.body).dig("finances_poles", "pots", "items")
    assert_match(/Jardins d'ici/, pots.find { _1["kind"] == "project" }["label"])
  end

  test "v2: the « Bilan » tab serves the statement and the API closes the three confirmed shares" do
    connecte!(@admin)
    get "/api/v1/my/academy/sessions/#{@list.id}/finances"
    assert_response :success
    c = JSON.parse(response.body).dig("academy_session_finances", "contribution")
    assert_equal [ "experience", "open", true ], c.values_at("kind", "status", "can_close")
    assert_equal({ "net_cents" => 14_000, "trainer_cents" => 9_800, "pole_cents" => 2_800, "project_cents" => 1_400 }, c["figures"])
    assert_equal [ 18_000, 4_000, 13_800, "Jardins d'ici", 70 ],
                 [ c.dig("experience", "revenue_cents"), c.dig("experience", "reimbursed_cents"), c.dig("experience", "invoice_cents"),
                   c.dig("experience", "pot_name"), c.dig("experience", "rule", "trainer_percent") ]

    post "/api/v1/participant_lists/#{@list.id}/finance_closing", headers: { "Origin" => "http://www.example.com" }, params: { figures: c["figures"] }, as: :json
    assert_response :created
    closing = ContributionClosing.find_by!(project: @activity)
    assert_equal [ 0, 2_800, 1_400, 9_800 ], [ closing.common_pot_cents, closing.pole_pot_cents, closing.project_pot_cents, closing.trainer_cents ]
  end

  test "le formateur lit son décompte et le montant à facturer dans My Semisto" do
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(@member) }
    get "/my/experience/#{@activity.id}"
    assert_response :success
    assert_select "[data-testid=experience-my-statement]" do
      assert_select "[data-testid=experience-figure-invoice]", text: /138,00/
      assert_select "[data-testid=experience-invoice-to]", text: /BE 0123.456.789/
    end

    # Les avis des participants, anonymes pour le formateur.
    session = Recording.where(bucket_id: @activity.id, recordable_type: "ScheduleEntry").first.recordable
    participant = ExperienceBroadcast.recipients(@activity).first
    MySemisto::FeedbackSubmission.call(activity: @activity, contact: participant.contact, session_id: session.id,
                                       rating: "4", would_recommend: "1", comment: "Très concret.")
    get "/my/experience/#{@activity.id}"
    assert_select "[data-testid=experience-feedbacks]" do
      assert_select "[data-testid=experience-feedbacks-summary]", text: %r{1 avis · 4,0 / 5 · 100 %}
      assert_select "[data-testid=experience-feedback]", text: /Très concret/
      assert_select "*", text: /#{participant.contact.first_name}/, count: 0
    end

    # En volontariat : pas de facture, l'indemnité et le solde en Semos.
    @proposal.update!(billing_mode: "volunteer")
    get "/my/experience/#{@activity.id}"
    assert_select "[data-testid=experience-volunteer]", text: /Semos/
    assert_select "[data-testid=experience-invoice-to]", 0
  end

  test "avant le jour, le formateur voit la rentabilité selon le nombre d'inscrits" do
    travel_to Time.zone.local(2026, 10, 15, 10)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(@member) }
    get "/my/experience/#{@activity.id}"
    assert_response :success
    assert_select "[data-testid=experience-my-statement]", 0
    # 50 € par inscrit (TVA 0 % ici), 40 € de frais saisis, 70 % au formateur.
    assert_select "[data-testid=experience-profitability]" do
      assert_select "[data-testid=profitability-now]", text: /3 inscrits.*150,00.*40,00.*77,00/m
      assert_select "[data-testid=profitability-min]", text: /2 inscrits.*100,00.*42,00/m
      assert_select "[data-testid=profitability-max]", text: /12 inscrits.*600,00.*392,00/m
    end

    # Annulée, la session n'a plus de rentabilité à montrer.
    @proposal.update_columns(cancelled_at: Time.current)
    get "/my/experience/#{@activity.id}"
    assert_select "[data-testid=experience-profitability]", 0
  end

  test "la coordination publie une répartition depuis Academy" do
    connecte!(@admin)
    InterfaceGrant.create!(user: @admin, interface: "academio", hub: @hub)
    get academio_experience_share_rules_path
    assert_response :success
    assert_select "[data-testid=shares-current]", text: /70 \/ 20 \/ 10/
    post academio_experience_share_rules_path, params: { experience_share_rule: { effective_from: "2027-01-01", trainer_percent: 60,
                                                                                    pole_percent: 25, project_percent: 15, pot_project_id: @garden.id } }
    assert_redirected_to academio_experience_share_rules_path
    assert_equal 60, @hub.experience_share_rules.find_by!(effective_from: Date.new(2027, 1, 1)).trainer_percent
  end

  private

  def connecte!(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end
end
