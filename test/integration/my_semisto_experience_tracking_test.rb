require "test_helper"

# Semisto Experience (2026-10-08) — étape 5 : après l'activité, le formateur
# coche les présences et encode ses frais (justificatif obligatoire). Un frais
# encodé est une dépense « en traitement », en remboursement, au formateur comme
# bénéficiaire, ventilée sur la session ; un frais « non prévu » prévient la
# coordination.
class MySemistoExperienceTrackingTest < ActionDispatch::IntegrationTest
  include PortalOnDedicatedHost

  include ActionMailer::TestHelper

  setup do
    MySemisto::AuthThrottle.reset!
    travel_to Time.zone.local(2026, 9, 1, 10) # la date accepte encore des propositions
    @user = users(:one)
    @hub = hubs(:wallonie)
    @member = Member.create!(email: "julien@example.com", name: "Julien Greffeur", locale: "fr")
    MemberEnrollment.create!(member: @member, hub: @hub, status: "active", joined_on: Date.current)
    type = @hub.training_types.create!(name: "Semisto Experience", experience: true)
    @slot = @hub.experience_slots.create!(training_type: type, date: Date.new(2026, 10, 20), start_time: "09:30", end_time: "15:30",
                                                proposals_deadline: Date.new(2026, 10, 1))
    @contact = @hub.contacts.create!(kind: "person", first_name: "Julien", last_name: "Greffeur", email: "julien@example.com")
    trainer = ExperienceTrainer.for_contact!(hub: @hub, contact: @contact)
    agreement = @hub.experience_agreements.create!(body: "Art.")
    @proposal = @hub.experience_proposals.new(experience_slot: @slot, experience_trainer: trainer, title: "Greffer ses fruitiers",
                                              summary: "Une journée.", min_participants: 3, max_participants: 12, price_euros: "60",
                                              billing_name: "Julien", billing_number: "BE01",
                                              planned_costs: [ { label: "Porte-greffes", amount_euros: "40" } ])
    @proposal.accept_agreement!(agreement)
    @proposal.save!
    @activity = @proposal.select!(by: @user)
    travel_to Time.zone.local(2026, 10, 8, 10)
    @lou = enroll("Lou", "lou@example.com")
    @zoe = enroll("Zoé", "zoe@example.com")
    @entry = Recording.active.find_by!(recordable_type: "ScheduleEntry", bucket_id: @activity.id).recordable
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(@member) }
  end

  teardown do
    travel_back
    MySemisto::AuthThrottle.reset!
  end

  def enroll(first_name, email)
    list = @activity.participant_list_root(creator: @user)
    contact = @hub.contacts.create!(kind: "person", first_name: first_name, last_name: "Inscrite", email: email)
    Recording.compose!(bucket: @activity, creator: @user, parent: list,
                       recordable: Participant.new(contact: contact, status: "registered"), title: contact.display_name).recordable
  end

  def receipt = fixture_file_upload("document.pdf", "application/pdf")

  test "les présences se cochent à partir du jour de la séance" do
    get "/my/experience/#{@activity.id}/attendance"
    assert_response :success
    assert_select "[data-testid=attendance-row]", 2
    assert_select "[data-testid=attendance-not-yet]"
    post "/my/experience/#{@activity.id}/attendance", params: { present: [ "#{@entry.id}-#{@lou.id}" ] }
    assert_equal 0, Attendance.count

    travel_to Time.zone.local(2026, 10, 20, 16) do
      post "/my/experience/#{@activity.id}/attendance", params: { present: [ "#{@entry.id}-#{@lou.id}" ] }
      assert_redirected_to "/my/experience/#{@activity.id}/attendance"
      assert Attendance.find_by(schedule_entry: @entry, participant: @lou).present
      assert_not Attendance.find_by(schedule_entry: @entry, participant: @zoe).present

      post "/my/experience/#{@activity.id}/attendance", params: { present: [ "#{@entry.id}-#{@zoe.id}" ] }
      assert_not Attendance.find_by(schedule_entry: @entry, participant: @lou).present
      assert Attendance.find_by(schedule_entry: @entry, participant: @zoe).present
    end
  end

  test "un frais prévu devient une dépense à rembourser au formateur, ventilée sur la session" do
    assert_no_enqueued_emails do
      post "/my/experience/#{@activity.id}/expenses", params: { expense: { planned_cost: "0", name: "", supplier: "Pépinière X",
                                                                         invoice_date: "2026-10-15", amount_excl_vat_euros: "38,50", document: receipt } }
    end
    assert_redirected_to "/my/experience/#{@activity.id}/expenses"
    expense = Expense.last
    assert_equal "Porte-greffes", expense.name
    assert_equal 3850, expense.total_incl_vat_cents
    assert_equal "processing", expense.status
    assert_equal "reimbursement", expense.payment_type
    assert_equal @contact, expense.beneficiary_contact
    assert_equal @activity.id, expense.allocations.sole.project_id
    assert_not expense.experience_unplanned?
    assert expense.documents.attached?

    get "/my/experience/#{@activity.id}/expenses"
    assert_select "[data-testid=experience-expense]", 1

    delete "/my/experience/#{@activity.id}/expenses/#{expense.id}"
    assert_not Expense.exists?(expense.id)
  end

  test "un frais non prévu est marqué et prévient la coordination ; sans justificatif, refusé" do
    assert_enqueued_emails 1 do
      post "/my/experience/#{@activity.id}/expenses", params: { expense: { planned_cost: "unplanned", name: "Ficelle", amount_excl_vat_euros: "6", document: receipt } }
    end
    expense = Expense.last
    assert expense.experience_unplanned?
    mail = ExperienceMailer.unplanned_expense(expense)
    assert_equal [ ExperienceMailer::ACADEMY_INBOX ], mail.to
    assert_includes mail.text_part.body.to_s, "Ficelle"

    assert_no_difference -> { Expense.count } do
      post "/my/experience/#{@activity.id}/expenses", params: { expense: { planned_cost: "0", amount_excl_vat_euros: "6" } }
    end
    assert_response :unprocessable_entity

    expense.update!(status: "paid")
    delete "/my/experience/#{@activity.id}/expenses/#{expense.id}"
    assert Expense.exists?(expense.id)
  end

  test "un autre membre n'atteint ni les présences ni les frais" do
    anne = Member.create!(email: "anne@example.com", name: "Anne", locale: "fr")
    MemberEnrollment.create!(member: anne, hub: @hub, status: "active", joined_on: Date.current)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(anne) }
    get "/my/experience/#{@activity.id}/expenses"
    assert_response :not_found
    post "/my/experience/#{@activity.id}/attendance", params: { present: [] }
    assert_response :not_found
  end
end
