require "test_helper"

# The payment plan of a registration, posed from the v2 « Inscrit·es » screen
# (`POST /api/v1/participants/:id/payment_plan`) and from the v1 row
# (`POST /payment_plans`). Both read the typed rows through
# `PaymentPlan.read_rows`: an amount is read like every typed amount
# (`EnteredAmount`), and a row that does not read is refused with its number,
# never saved as something else nor dropped.
class PaymentPlanRowsTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze
  UNREADABLE = [ "1,555", "1.234", "1_000", "1e9", "Infinity", "NaN", "-", "1,2,3", "abc" ].freeze

  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    sign_in_as @me
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Concevoir sa forêt comestible", kind: "academy", academy_status: "planned",
                               registration_mode: "closed", creator: @me, access: "invite_only")
    @project.project_memberships.create!(user: @me)
    @list = @project.tools.find_by(kind: "participant_list")&.root_recording ||
            @project.install_tool!(kind: "participant_list", name: "Formation", creator: @me).root_recording
    category = Recording.compose!(bucket: @project, creator: @me, parent: @list,
                                  recordable: ParticipantCategory.new(label: "Participation", price_cents: 30_000, deposit_cents: 10_000), title: "Participation")
    contact = @hub.contacts.create!(kind: "person", first_name: "Nina", last_name: "Exemple", email: "nina@exemple.org")
    @rec = Recording.compose!(bucket: @project, creator: @me, parent: @list,
                              recordable: Participant.new(contact: contact, status: "registered", source: "manual", participant_category_id: category.recordable_id),
                              title: "Nina")
    @participant = @rec.recordable
    @participant.payments.create!(amount_cents: 10_000, kind: "deposit", status: "pending")
  end

  def api_post(rows)
    post "/api/v1/participants/#{@rec.id}/payment_plan", headers: ORIGIN, params: { installments: rows }, as: :json
  end

  def error = JSON.parse(response.body)["error"]

  test "API: amounts in euros or cents, blank rows skipped, labels defaulted, pending payments replaced" do
    api_post([ { amount_euros: "1 234,50", due_on: "2027-01-05", label: "" },
               { amount_euros: "", due_on: "", label: "" },
               { amount_cents: 65_550, due_on: "2027-03-05", label: "Mars" } ])
    assert_response :created
    plan = @participant.reload.payment_plan
    assert_equal [ 123_450, 65_550 ], plan.payment_installments.map(&:amount_cents)
    assert_equal [ "Acompte", "Mars" ], plan.payment_installments.map(&:label)
    assert_equal [ Date.new(2027, 1, 5), Date.new(2027, 3, 5) ], plan.payment_installments.map(&:due_on)
    assert_equal [ 123_450, 65_550 ], @participant.payments.where(status: "pending").order(:id).pluck(:amount_cents),
                 "the form's pending deposit is replaced by one pending payment per installment"
  end

  test "API: an unreadable amount is refused with its row named, and nothing changes" do
    UNREADABLE.each do |text|
      api_post([ { amount_euros: "100", due_on: "", label: "" }, { amount_euros: text, due_on: "", label: "" } ])
      assert_response :unprocessable_content, "« #{text} » must be refused"
      assert_equal "invalid_payment_plan", error["code"]
      assert_equal "installments.1.amount", error["field"]
      assert_equal I18n.t("echeancier.errors.amount_unreadable", n: 2), error["message"]
    end
    assert_nil @participant.reload.payment_plan
    assert_equal [ 10_000 ], @participant.payments.pluck(:amount_cents), "the pending deposit is still there"
  end

  test "API: zero, negative, too big, fractional cents, missing amount and bad dates are refused" do
    checkboxes = [
      [ { amount_euros: "0" }, "installments.0.amount", :amount_not_positive ],
      [ { amount_euros: "-12" }, "installments.0.amount", :amount_not_positive ],
      [ { amount_cents: 0 }, "installments.0.amount", :amount_not_positive ],
      [ { amount_cents: -500 }, "installments.0.amount", :amount_not_positive ],
      [ { amount_cents: 12.5 }, "installments.0.amount", :amount_unreadable ],
      [ { amount_cents: "12a" }, "installments.0.amount", :amount_unreadable ],
      [ { amount_euros: "21474837" }, "installments.0.amount", :amount_too_big ],
      [ { amount_cents: 2_147_483_648 }, "installments.0.amount", :amount_too_big ],
      [ { amount_euros: "", label: "Solde" }, "installments.0.amount", :amount_missing ],
      [ { amount_euros: "100", due_on: "05/01/2027" }, "installments.0.due_on", :date_unreadable ],
      [ { amount_euros: "100", due_on: "2027-02-30" }, "installments.0.due_on", :date_unreadable ]
    ]
    checkboxes.each do |row, field, key|
      api_post([ row ])
      assert_response :unprocessable_content, row.inspect
      assert_equal field, error["field"], row.inspect
      assert_equal I18n.t("echeancier.errors.#{key}", n: 1), error["message"], row.inspect
    end
    assert_nil @participant.reload.payment_plan
  end

  test "API: the largest int4 amount is accepted, every row empty is refused" do
    api_post([ { amount_cents: 2_147_483_647 } ])
    assert_response :created
    api_post([ { amount_euros: "", due_on: "", label: "" } ])
    assert_response :unprocessable_content
    assert_equal I18n.t("echeancier.errors.empty"), error["message"]
    assert_nil error["field"]
  end

  test "API: replacing a plan keeps what was paid, and unmark puts a hand-ticked installment back" do
    api_post([ { amount_euros: "100" }, { amount_euros: "200" } ])
    first = @participant.reload.payment_plan.payment_installments.first
    post "/api/v1/participants/#{@rec.id}/payment_plan/installments/#{first.id}/mark_paid", headers: ORIGIN
    assert_response :success
    assert first.reload.unmarkable?

    get "/api/v1/my/academy/sessions/#{@list.id}"
    row = JSON.parse(response.body).dig("academy_session", "inscriptions").find { |l| l["id"] == @rec.id }
    assert_equal [ true, false ], row.dig("echeancier", "echeances").map { |e| e["unmarkable"] }
    assert_equal 30_000, row.dig("echeancier", "total_cents")

    post "/api/v1/participants/#{@rec.id}/payment_plan/installments/#{first.id}/unmark_paid", headers: ORIGIN
    assert_response :success
    assert_equal 0, @participant.reload.paid_cents

    post "/api/v1/participants/#{@rec.id}/payment_plan/installments/#{first.id}/mark_paid", headers: ORIGIN
    api_post([ { amount_euros: "150" }, { amount_euros: "150" } ])
    assert_response :created
    assert_equal 10_000, @participant.reload.paid_cents, "a paid payment never moves when the plan is replaced"
    assert_equal [ 15_000, 15_000 ], @participant.payment_plan.payment_installments.map(&:amount_cents)
  end

  test "v1: the same rows are read the same way, and an unreadable one is refused with an alert" do
    UNREADABLE.each do |text|
      post payment_plans_path(participant_recording_id: @rec.id),
           params: { payment_plan: { installments: { "0" => { amount_euros: "120", due_on: "", label: "" }, "1" => { amount_euros: text, due_on: "", label: "" } } } }
      assert_redirected_to participant_list_path(@list)
      assert_equal I18n.t("echeancier.errors.amount_unreadable", n: 2), flash[:alert], "« #{text} »"
    end
    assert_nil @participant.reload.payment_plan

    post payment_plans_path(participant_recording_id: @rec.id),
         params: { payment_plan: { installments: { "0" => { amount_euros: "21474837", due_on: "", label: "" } } } }
    assert_equal I18n.t("echeancier.errors.amount_too_big", n: 1), flash[:alert]

    post payment_plans_path(participant_recording_id: @rec.id),
         params: { payment_plan: { installments: { "0" => { amount_euros: "1.234,50", due_on: "2027-01-05", label: "" }, "1" => { amount_euros: "", due_on: "", label: "" } } } }
    assert_equal I18n.t("echeancier.flash.saved"), flash[:notice]
    assert_equal [ 123_450 ], @participant.reload.payment_plan.payment_installments.map(&:amount_cents)
  end

  test "another hub's registration is out of reach: 404, nothing saved" do
    other_hub = Hub.where.not(id: @hub.id).first
    project = Project.create!(hub: other_hub, name: "Ailleurs", kind: "academy", creator: @me)
    list = project.tools.find_by(kind: "participant_list")&.root_recording ||
           project.install_tool!(kind: "participant_list", name: "Formation", creator: @me).root_recording
    contact = other_hub.contacts.create!(kind: "person", first_name: "Zoé", email: "zoe@exemple.org")
    rec = Recording.compose!(bucket: project, creator: @me, parent: list, recordable: Participant.new(contact: contact, status: "registered"), title: "Zoé")
    post "/api/v1/participants/#{rec.id}/payment_plan", headers: ORIGIN, params: { installments: [ { amount_euros: "100" } ] }, as: :json
    assert_response :not_found
    assert_nil rec.recordable.reload.payment_plan
  end
end
