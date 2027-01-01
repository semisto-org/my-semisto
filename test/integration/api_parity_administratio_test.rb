require "test_helper"

# Parité interface ↔ API (2026-10-05) — domaine « administratio » : chaque geste
# d'écriture des écrans Administratio, Finances (dépense prévue) et Adminland
# (fusion de personnes) a son endpoint, qui appelle la MÊME méthode de modèle que
# l'écran et oppose les MÊMES refus. Pour chaque endpoint : le cas nominal (l'effet
# est vérifié en base) et au moins un refus (scope, admin, auteur, hub ou 404).
#
# Envois en masse : aucun e-mail réel ne part — le banc est en `delivery_method
# :test`, les e-mails sont MIS EN FILE (deliver_later) et comptés, jamais livrés.
class ApiParityAdministratioTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  setup do
    @hub = hubs(:wallonie)
    @other_hub = hubs(:catalunya)
    @admin = users(:one)  # admin de wallonie (et de catalunya)
    @member = users(:two) # simple membre de wallonie
    grant!(@admin, :administratio, hub: @hub)
    @auth = bearer(@admin, %w[administratio])
    @cash_register = CashAccount.cash_register_for(@hub)
  end

  # ── Garde commune : le scope `administratio`, recoupé au grant du porteur ──

  test "every new administratio write refuses a token without the scope, or a bearer without the grant" do
    projecto = bearer(@admin, %w[projecto])
    post "/api/v1/administratio/members/fee_campaign", headers: projecto
    assert_response :forbidden
    assert_equal "insufficient_scope", error_code

    without_grant = bearer(@member, %w[administratio]) # le membre n'a PAS le grant ici
    post "/api/v1/administratio/products", headers: without_grant, params: { name: "X", price_cents: 100, vat_rate: "6" }, as: :json
    assert_response :forbidden
    assert_equal "insufficient_scope", error_code
  end

  # ── Pièces : suppression, retrait d'un justificatif, multi-pôles ─────────────

  test "DELETE expense destroys the hub's expense, never another hub's" do
    expense = @hub.expenses.create!(name: "Terreau", vat_rate: "21", amount_excl_vat_cents: 1_000)
    assert_difference -> { @hub.expenses.count }, -1 do
      delete "/api/v1/administratio/expenses/#{expense.id}", headers: @auth, params: { reason: "Doublon" }
    end
    assert_response :no_content

    foreign = @other_hub.expenses.create!(name: "Ailleurs", vat_rate: "21", amount_excl_vat_cents: 1_000)
    delete "/api/v1/administratio/expenses/#{foreign.id}", headers: @auth
    assert_response :not_found
    assert Expense.exists?(foreign.id)
  end

  test "DELETE expense document removes ONE receipt and keeps the others" do
    expense = @hub.expenses.create!(name: "Deux pièces", vat_rate: "21", amount_excl_vat_cents: 1_000)
    attach_pdf(expense, "a.pdf")
    attach_pdf(expense, "b.pdf")
    first = expense.documents.attachments.order(:id).first

    delete "/api/v1/administratio/expenses/#{expense.id}/documents/#{first.id}", headers: @auth
    assert_response :success
    assert_equal %w[b.pdf], expense.reload.documents.attachments.map { |a| a.filename.to_s }

    other = @hub.expenses.create!(name: "Autre", vat_rate: "21", amount_excl_vat_cents: 1_000)
    attach_pdf(other, "c.pdf")
    delete "/api/v1/administratio/expenses/#{expense.id}/documents/#{other.documents.attachments.first.id}", headers: @auth
    assert_response :not_found, "la pièce jointe d'une AUTRE dépense est introuvable par celle-ci"
  end

  test "expense create accepts the form's multi-pole list and multi-rate lines; a foreign pole is refused" do
    design = @hub.poles.create!(label: "Design Lab", position: 1)
    academy = @hub.poles.create!(label: "Academy", position: 2)
    post "/api/v1/administratio/expenses", headers: @auth, as: :json, params: {
      name: "Multi", pole_ids: [ design.id, academy.id ],
      lines_attributes: [ { label: "Plants", amount_euros: "100", vat_rate: "6" },
                          { label: "Outils", amount_euros: "10", vat_rate: "21" } ]
    }
    assert_response :created
    expense = Expense.find(JSON.parse(response.body).dig("expense", "id"))
    assert_equal [ design.id, academy.id ].sort, expense.pole_ids.sort
    assert_equal 2, expense.lines.count

    foreign_pole = @other_hub.poles.create!(label: "Pôle étranger")
    post "/api/v1/administratio/expenses", headers: @auth, as: :json,
         params: { name: "Fuite", vat_rate: "21", amount_excl_vat_cents: 100, pole_ids: [ design.id, foreign_pole.id ] }
    assert_response :unprocessable_content
  end

  test "DELETE revenue and its document, never another hub's" do
    revenue = @hub.revenues.create!(name: "Vente", vat_rate: "21", amount_excl_vat_cents: 1_000)
    attach_pdf(revenue, "r1.pdf")
    attach_pdf(revenue, "r2.pdf")
    first = revenue.documents.attachments.order(:id).first

    delete "/api/v1/administratio/revenues/#{revenue.id}/documents/#{first.id}", headers: @auth
    assert_response :success
    assert_equal 1, revenue.reload.documents.attachments.count

    assert_difference -> { @hub.revenues.count }, -1 do
      delete "/api/v1/administratio/revenues/#{revenue.id}", headers: @auth
    end
    assert_response :no_content

    foreign = @other_hub.revenues.create!(name: "Ailleurs", vat_rate: "21", amount_excl_vat_cents: 1_000)
    delete "/api/v1/administratio/revenues/#{foreign.id}", headers: @auth
    assert_response :not_found
  end

  # ── Grand livre : saisie manuelle, payer/encaisser + rapprocher ─────────────

  test "POST/PATCH/DELETE transaction: a signed movement on the hub's cash box" do
    post "/api/v1/administratio/transactions", headers: @auth, as: :json,
         params: { amount_cents: 1_250, direction: "out", date: "2026-05-02", counterpart: "Brico", memo: "Clous" }
    assert_response :created
    tx = @cash_register.transactions.find(JSON.parse(response.body).dig("transaction", "id"))
    assert_equal(-1_250, tx.amount_cents)

    patch "/api/v1/administratio/transactions/#{tx.id}", headers: @auth, as: :json, params: { memo: "Vis" }
    assert_response :success
    assert_equal "Vis", tx.reload.memo

    assert_difference -> { @cash_register.transactions.count }, -1 do
      delete "/api/v1/administratio/transactions/#{tx.id}", headers: @auth, params: { reason: "Saisie en double" }
    end
    assert_response :no_content
  end

  test "transaction create refuses a zero amount, and a foreign cash account is a 404 (never a silent fallback)" do
    post "/api/v1/administratio/transactions", headers: @auth, as: :json,
         params: { amount_cents: 0, direction: "in", date: "2026-05-02" }
    assert_response :unprocessable_content

    foreign_account = CashAccount.cash_register_for(@other_hub)
    post "/api/v1/administratio/transactions", headers: @auth, as: :json,
         params: { amount_cents: 500, direction: "in", date: "2026-05-02", cash_account_id: foreign_account.id }
    assert_response :not_found
    assert_equal 0, foreign_account.transactions.count
    assert_equal 0, @cash_register.transactions.where(amount_cents: 500).count, "rien ne s'écrit sur la caisse du hub non plus"
  end

  test "propositions returns the scored proposals of the screen, never another hub's movement" do
    @hub.expenses.create!(name: "Honoraires", supplier: "Fiduciaire Namur", amount_excl_vat_euros: "450", vat_rate: "0",
                          status: "processing", payment_type: "bank_transfer", invoice_date: Date.current - 2)
    tx = @cash_register.transactions.create!(date: Date.current, amount_euros: "450", direction: "out", counterpart: "Fiduciaire Namur")
    get "/api/v1/administratio/transactions/#{tx.id}/proposals", headers: @auth
    assert_response :success
    proposal = response.parsed_body["proposals"].sole
    assert_equal "sur", proposal["level"]
    assert proposal["obvious"]
    assert_equal 2, proposal["days_apart"]
    assert_includes proposal["reasons"], "même contrepartie"
    assert_equal "/administratio/transactions/#{tx.id}/reconcile", proposal["action"]["path"]

    elsewhere = CashAccount.cash_register_for(@other_hub).transactions.create!(date: Date.current, amount_euros: "1", direction: "out")
    get "/api/v1/administratio/transactions/#{elsewhere.id}/proposals", headers: @auth
    assert_response :not_found
  end

  test "reconcile_km pays an approved claim and reconciles the movement; a submitted claim is not found" do
    claim = @hub.mileage_claims.create!(user: @member, kilometers: 100, period: "04-06/2026")
    claim.approve!(by: @admin)
    tx = @cash_register.transactions.create!(date: Date.current, amount_cents: -claim.amount_cents,
                                      counterpart: "KM", source: "manual", status: "unmatched", currency: "EUR")

    post "/api/v1/administratio/transactions/#{tx.id}/reconcile_km", headers: @auth, as: :json, params: { claim_id: claim.id }
    assert_response :success
    assert claim.reload.paid?
    assert_equal claim.expense, tx.reload.reconciled_document
    assert_equal "matched", tx.status

    pending_claim = @hub.mileage_claims.create!(user: @member, kilometers: 10, period: "07/2026")
    tx2 = @cash_register.transactions.create!(date: Date.current, amount_cents: -pending_claim.amount_cents,
                                       counterpart: "KM", source: "manual", status: "unmatched", currency: "EUR")
    post "/api/v1/administratio/transactions/#{tx2.id}/reconcile_km", headers: @auth, as: :json, params: { claim_id: pending_claim.id }
    assert_response :not_found
    assert_not pending_claim.reload.paid?
  end

  test "reconcile_registration cashes in a pending fee payment of the hub; another hub's payment is not found" do
    fee = pending_fee(member_enrollments(:two_wallonie), @hub)
    payment = Payment.create!(payable: fee, amount_cents: 2_000, kind: "full", status: "pending")
    tx = @cash_register.transactions.create!(date: Date.current, amount_cents: 2_000,
                                      counterpart: "VIREMENT", source: "manual", status: "unmatched", currency: "EUR")

    assert_difference -> { @hub.revenues.count }, 1 do
      post "/api/v1/administratio/transactions/#{tx.id}/reconcile_registration", headers: @auth, as: :json,
           params: { payment_id: payment.id }
    end
    assert_response :success
    assert payment.reload.paid?
    revenue = tx.reload.reconciled_document
    assert_kind_of Revenue, revenue
    assert_equal "Cotisations", revenue.category
    assert_equal revenue.total_incl_vat_cents, revenue.contribution_cents # 2026-10-21 — tout au fonctionnement

    foreign_fee = pending_fee(member_enrollments(:one_catalunya), @other_hub)
    foreign_payment = Payment.create!(payable: foreign_fee, amount_cents: 2_000, kind: "full", status: "pending")
    tx2 = @cash_register.transactions.create!(date: Date.current, amount_cents: 2_000,
                                       counterpart: "AILLEURS", source: "manual", status: "unmatched", currency: "EUR")
    post "/api/v1/administratio/transactions/#{tx2.id}/reconcile_registration", headers: @auth, as: :json,
         params: { payment_id: foreign_payment.id }
    assert_response :not_found
    assert_not foreign_payment.reload.paid?
  end

  # ── Structures ──────────────────────────────────────────────────────────────

  test "POST/PATCH/DELETE structure; a structure carrying pieces is not deletable" do
    post "/api/v1/administratio/structures", headers: @auth, as: :json,
         params: { name: "Nouvelle ASBL", vat_regime: "franchise", iban: "BE00 0000 0000 0000" }
    assert_response :created
    structure = @hub.structures.find(JSON.parse(response.body).dig("structure", "id"))
    assert_equal "franchise", structure.vat_regime

    patch "/api/v1/administratio/structures/#{structure.id}", headers: @auth, as: :json, params: { enterprise_number: "0123.456.789" }
    assert_response :success
    assert_equal "0123.456.789", structure.reload.enterprise_number

    delete "/api/v1/administratio/structures/#{structure.id}", headers: @auth
    assert_response :no_content
    assert_not Structure.exists?(structure.id)

    carrying = structures(:semisto_asbl)
    @hub.expenses.create!(name: "Pièce", vat_rate: "21", amount_excl_vat_cents: 100, structure: carrying)
    delete "/api/v1/administratio/structures/#{carrying.id}", headers: @auth
    assert_response :unprocessable_content
    assert_equal "undeletable", error_code
    assert Structure.exists?(carrying.id)
  end

  # ── Notes de frais km : décision, paiement, retrait ────────────────────────

  test "an admin approves a member's claim; the decider is the token bearer" do
    claim = @hub.mileage_claims.create!(user: @member, kilometers: 100, period: "01-03/2026")
    post "/api/v1/administratio/mileage_claims/#{claim.id}/approve", headers: @auth
    assert_response :success
    claim.reload
    assert_equal "approved", claim.status
    assert_equal @admin, claim.decided_by
  end

  test "a simple member decides nothing, even on their own claim" do
    grant!(@member, :administratio, hub: @hub)
    claim = @hub.mileage_claims.create!(user: @member, kilometers: 100, period: "01-03/2026")
    post "/api/v1/administratio/mileage_claims/#{claim.id}/approve", headers: bearer(@member, %w[administratio])
    assert_response :forbidden
    assert_equal "not_decidable", error_code
    assert_equal "submitted", claim.reload.status
  end

  test "reject records the reason; a member cannot even see another member's claim" do
    claim = @hub.mileage_claims.create!(user: @admin, kilometers: 30, period: "2026")
    other = @hub.mileage_claims.create!(user: @member, kilometers: 40, period: "2026")
    post "/api/v1/administratio/mileage_claims/#{other.id}/reject", headers: @auth, as: :json,
         params: { decision_reason: "Période déjà remboursée" }
    assert_response :success
    assert_equal "rejected", other.reload.status
    assert_equal "Période déjà remboursée", other.decision_reason

    grant!(@member, :administratio, hub: @hub)
    post "/api/v1/administratio/mileage_claims/#{claim.id}/reject", headers: bearer(@member, %w[administratio])
    assert_response :not_found
    assert_equal "submitted", claim.reload.status
  end

  test "mark_paid generates the reimbursement expense (admin only, approved only)" do
    claim = @hub.mileage_claims.create!(user: @member, kilometers: 200, period: "01-03/2026")

    post "/api/v1/administratio/mileage_claims/#{claim.id}/mark_paid", headers: @auth
    assert_response :unprocessable_content
    assert_equal "not_payable", error_code

    claim.approve!(by: @admin)
    grant!(@member, :administratio, hub: @hub)
    post "/api/v1/administratio/mileage_claims/#{claim.id}/mark_paid", headers: bearer(@member, %w[administratio])
    assert_response :forbidden
    assert_not claim.reload.paid?

    assert_difference -> { @hub.expenses.count }, 1 do
      post "/api/v1/administratio/mileage_claims/#{claim.id}/mark_paid", headers: @auth, as: :json, params: { paid_on: "2026-05-02" }
    end
    assert_response :success
    claim.reload
    assert claim.paid?
    assert_equal Date.new(2026, 5, 2), claim.paid_on
    assert_equal claim.amount_cents, claim.expense.total_incl_vat_cents
  end

  test "the author withdraws a submitted claim; an admin deletes any claim without an expense, never one with" do
    grant!(@member, :administratio, hub: @hub)
    claim = @hub.mileage_claims.create!(user: @member, kilometers: 100, period: "01-03/2026")
    assert_difference -> { @hub.mileage_claims.count }, -1 do
      delete "/api/v1/administratio/mileage_claims/#{claim.id}", headers: bearer(@member, %w[administratio])
    end
    assert_response :no_content

    # 2026-10-20 — KM-9 : payée en 2024 sans pièce, l'admin la supprime.
    orphan = @hub.mileage_claims.create!(user: @admin, kilometers: 806, period: "2024", status: "paid")
    delete "/api/v1/administratio/mileage_claims/#{orphan.id}", headers: @auth
    assert_response :unprocessable_content # motif exigé
    assert MileageClaim.exists?(orphan.id)
    delete "/api/v1/administratio/mileage_claims/#{orphan.id}", headers: @auth, as: :json, params: { reason: "Jamais remboursée, 2024" }
    assert_response :no_content
    assert_not MileageClaim.exists?(orphan.id)
    event = FinanceAuditEvent.where(auditable_type: "MileageClaim", auditable_id: orphan.id, action: "deleted").sole
    assert_equal "Jamais remboursée, 2024", event.reason
    assert_equal 806, event.snapshot["kilometers"].to_i

    expensed = @hub.mileage_claims.create!(user: @member, kilometers: 50, period: "2026")
    expensed.approve!(by: @admin)
    expensed.mark_paid!
    delete "/api/v1/administratio/mileage_claims/#{expensed.id}", headers: @auth
    assert_response :forbidden
    assert_equal "undeletable", error_code
    assert MileageClaim.exists?(expensed.id)
  end

  test "PATCH edits a claim: only the keys sent, amount recomputed, km frozen once expensed" do
    claim = @hub.mileage_claims.create!(user: @member, kilometers: 100, period: "01-03/2026")
    patch "/api/v1/administratio/mileage_claims/#{claim.id}", headers: @auth, as: :json,
          params: { kilometers: 95.5, rate_cents: 40, journey: "Yvoir → Namur" }
    assert_response :success
    body = JSON.parse(response.body)["mileage_claim"]
    assert_equal 95.5, body["kilometers"]
    assert_equal 3_820, body["amount_cents"]
    assert_equal "Yvoir → Namur", body["journey"]
    assert_equal "01-03/2026", body["period"]

    claim.approve!(by: @admin)
    claim.mark_paid!
    patch "/api/v1/administratio/mileage_claims/#{claim.id}", headers: @auth, as: :json, params: { kilometers: 10 }
    assert_response :unprocessable_content
    assert_equal 95.5, claim.reload.kilometers.to_f

    patch "/api/v1/administratio/mileage_claims/#{claim.id}", headers: @auth, as: :json, params: { journey: "Corrigé" }
    assert_response :success
    assert_equal "Corrigé", claim.reload.journey
  end

  test "PATCH: the author edits only while submitted; another member never sees the claim" do
    grant!(@member, :administratio, hub: @hub)
    claim = @hub.mileage_claims.create!(user: @member, kilometers: 100, period: "2026")
    patch "/api/v1/administratio/mileage_claims/#{claim.id}", headers: bearer(@member, %w[administratio]), as: :json,
          params: { period: "Q1 2026" }
    assert_response :success

    claim.approve!(by: @admin)
    patch "/api/v1/administratio/mileage_claims/#{claim.id}", headers: bearer(@member, %w[administratio]), as: :json,
          params: { period: "Q2 2026" }
    assert_response :forbidden
    assert_equal "not_editable", error_code

    mine = @hub.mileage_claims.create!(user: @admin, kilometers: 5, period: "2026")
    patch "/api/v1/administratio/mileage_claims/#{mine.id}", headers: bearer(@member, %w[administratio]), as: :json,
          params: { period: "x" }
    assert_response :not_found
  end

  # ── Membres ─────────────────────────────────────────────────────────────────

  test "POST member creates the global Member and the enrollment; a blank email is refused" do
    assert_difference -> { @hub.member_enrollments.count }, 1 do
      post "/api/v1/administratio/members", headers: @auth, as: :json,
           params: { name: "Luce Nouvelle", email: "Luce@Example.com ", membership_type: "adherent" }
    end
    assert_response :created
    member = Member.find_by(email: "luce@example.com")
    assert_equal "Luce Nouvelle", member.name

    post "/api/v1/administratio/members", headers: @auth, as: :json, params: { name: "Sans email" }
    assert_response :bad_request
  end

  test "change_type journals the transition; another hub's enrollment is not found" do
    enrollment = member_enrollments(:one_wallonie)
    assert_difference -> { enrollment.membership_type_changes.count }, 1 do
      patch "/api/v1/administratio/members/#{enrollment.id}/change_type", headers: @auth, as: :json,
            params: { membership_type: "effectif", effective_on: "2026-06-15" }
    end
    assert_response :success
    assert_equal "effectif", enrollment.reload.membership_type
    assert_equal "effectif", JSON.parse(response.body).dig("member_enrollment", "membership_type")

    patch "/api/v1/administratio/members/#{member_enrollments(:one_catalunya).id}/change_type", headers: @auth, as: :json,
          params: { membership_type: "effectif" }
    assert_response :not_found
  end

  test "create_user_account opens the account and queues the sign-in email; twice is refused" do
    travel_to Date.new(2026, 9, 5) do # hors période calme (ISC-614)
      member = Member.create!(email: "sanscompte@example.com", name: "Sans Compte", locale: "fr")
      enrollment = MemberEnrollment.create!(member: member, hub: @hub, status: "active", joined_on: Date.current)

      assert_difference -> { User.count }, 1 do
        assert_enqueued_emails 1 do
          post "/api/v1/administratio/members/#{enrollment.id}/create_user_account", headers: @auth
        end
      end
      assert_response :created
      user = member.reload.user
      assert_equal "member", @hub.memberships.find_by(user: user).role
      assert JSON.parse(response.body)["email_sent"]
      assert_no_real_email!
    end

    assert_no_difference -> { User.count } do
      post "/api/v1/administratio/members/#{member_enrollments(:one_wallonie).id}/create_user_account", headers: @auth
    end
    assert_response :unprocessable_content
    assert_equal "already_user", error_code
  end

  test "mark_fee_paid settles the oldest pending fee (paid_manual, dated); none pending is refused" do
    enrollment = member_enrollments(:two_wallonie)
    fee = pending_fee(enrollment, @hub)

    assert_enqueued_emails 1 do # confirmation de paiement, mise en file
      patch "/api/v1/administratio/members/#{enrollment.id}/mark_fee_paid", headers: @auth, as: :json,
            params: { paid_on: "2026-07-10" }
    end
    assert_response :success
    fee.reload
    assert fee.paid?
    assert_equal "paid_manual", fee.source
    assert_equal Date.new(2026, 7, 10), fee.paid_at.to_date
    assert_no_real_email!

    patch "/api/v1/administratio/members/#{enrollment.id}/mark_fee_paid", headers: @auth
    assert_response :unprocessable_content
    assert_equal "no_pending_fee", error_code
  end

  test "send_fee_reminder emails one member about the oldest pending fee; nothing pending is refused" do
    enrollment = member_enrollments(:two_wallonie)
    fee = pending_fee(enrollment, @hub)

    assert_enqueued_emails 1 do
      post "/api/v1/administratio/members/#{enrollment.id}/send_fee_reminder", headers: @auth, as: :json
    end
    assert_response :success
    assert_equal fee.id, JSON.parse(response.body).dig("fee", "id")
    assert fee.reload.reminded_at.present?
    assert_no_real_email!

    fee.update!(status: "paid", paid_at: Time.current)
    post "/api/v1/administratio/members/#{enrollment.id}/send_fee_reminder", headers: @auth, as: :json
    assert_response :unprocessable_content
    assert_equal "no_reminder", error_code
  end

  test "promote_contacts promotes hub contacts with an offered fee and the welcome email; none promotable is refused" do
    c1 = @hub.contacts.create!(first_name: "Rita", last_name: "Un", email: "rita@example.com")
    c2 = @hub.contacts.create!(first_name: "Sam", last_name: "Deux", email: "sam@example.com")

    assert_difference -> { @hub.member_enrollments.count }, 2 do
      assert_enqueued_emails 2 do
        post "/api/v1/administratio/members/promote_contacts", headers: @auth, as: :json,
             params: { contact_ids: [ c1.id, c2.id ], send_welcome: true }
      end
    end
    assert_response :success
    assert_equal 2, JSON.parse(response.body)["promoted"]
    assert_equal :offered, Member.find_by(email: "rita@example.com").member_enrollments.find_by(hub: @hub).fee_status
    assert_no_real_email!

    foreign = @other_hub.contacts.create!(first_name: "Pau", last_name: "X", email: "pau@example.com")
    post "/api/v1/administratio/members/promote_contacts", headers: @auth, as: :json, params: { contact_ids: [ foreign.id ] }
    assert_response :unprocessable_content
    assert_equal "none_promoted", error_code
    assert_not Member.exists?(email: "pau@example.com")
  end

  test "fee_campaign (bulk email) queues one request per member not in good standing, and is idempotent" do
    travel_to Time.zone.local(2026, 12, 10, 12) # the 2026 campaign closes with its year
    MembershipFeeRate.create!(hub: @hub, membership_type: "adherent", amount_cents: 2_000,
                              valid_from: Date.new(2026, 1, 1), valid_until: Date.new(2027, 12, 31))
    expected = @hub.member_enrollments.count # fixtures : aucune cotisation payée

    assert_difference -> { MembershipFee.pending.count }, expected do
      assert_enqueued_emails expected do
        post "/api/v1/administratio/members/fee_campaign", headers: @auth
      end
    end
    assert_response :success
    assert_equal expected, JSON.parse(response.body)["sent"]
    assert_no_real_email!

    assert_no_difference -> { MembershipFee.count } do
      assert_no_enqueued_emails { post "/api/v1/administratio/members/fee_campaign", headers: @auth }
    end
    assert_equal 0, JSON.parse(response.body)["sent"]
  end

  test "conversion (bulk email): value emails then invitations after 7 days, each once" do
    MembershipFeeRate.create!(hub: @hub, membership_type: "adherent", amount_cents: 2_000,
                              valid_from: Date.new(2026, 1, 1), valid_until: Date.new(2028, 12, 31))
    offered = MemberEnrollment.create!(member: Member.create!(email: "offert@example.com", name: "Of Fert", locale: "fr"),
                                       hub: @hub, status: "active", joined_on: Date.current)
    offered.membership_fees.create!(hub: @hub, starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 12, 31),
                                    amount_cents: 0, source: "offered_manual", status: "paid", paid_at: Time.current)

    expected = OfferedMembershipConversion.new(@hub).value_pending.size
    assert_operator expected, :>=, 1
    assert_enqueued_emails expected do
      post "/api/v1/administratio/members/conversion_value_emails", headers: @auth
    end
    assert_response :success
    assert_not_nil offered.reload.conversion_value_sent_at
    assert_no_enqueued_emails { post "/api/v1/administratio/members/conversion_value_emails", headers: @auth }

    post "/api/v1/administratio/members/conversion_invitations", headers: @auth
    assert_equal 0, JSON.parse(response.body)["sent"], "le jour même, l'invitation n'est pas encore prête"

    travel 8.days do
      assert_difference -> { offered.membership_fees.pending.count }, 1 do
        post "/api/v1/administratio/members/conversion_invitations", headers: @auth
      end
    end
    assert_not_nil offered.reload.conversion_invited_at
    assert_no_real_email!
  end

  test "bulk emails refuse a token without the administratio scope, and send nothing" do
    assert_no_enqueued_emails do
      post "/api/v1/administratio/members/conversion_value_emails", headers: bearer(@admin, %w[projecto])
    end
    assert_response :forbidden
  end

  # ── Barème ───────────────────────────────────────────────────────────────────

  test "fee rates: create a future period (euros → cents), delete it; a started period is kept" do
    post "/api/v1/administratio/membership_fee_rates", headers: @auth, as: :json,
         params: { membership_type: "adherent", amount_euros: "25,50", valid_from: (Date.current + 1.year).to_s }
    assert_response :created
    rate = @hub.membership_fee_rates.find(JSON.parse(response.body).dig("rate", "id"))
    assert_equal 2_550, rate.amount_cents

    delete "/api/v1/administratio/membership_fee_rates/#{rate.id}", headers: @auth
    assert_response :no_content

    started = MembershipFeeRate.create!(hub: @hub, membership_type: "adherent", amount_cents: 2_000,
                                        valid_from: Date.current - 30)
    delete "/api/v1/administratio/membership_fee_rates/#{started.id}", headers: @auth
    assert_response :unprocessable_content
    assert MembershipFeeRate.exists?(started.id)
  end

  # ── Assemblées générales ─────────────────────────────────────────────────────

  test "general assemblies: create, update, remove one document, delete; a foreign structure is refused" do
    post "/api/v1/administratio/general_assemblies", headers: @auth, as: :json,
         params: { held_on: "2026-06-15", title: "AG 2026", structure_id: structures(:semisto_asbl).id }
    assert_response :created
    assembly = @hub.general_assemblies.find(JSON.parse(response.body).dig("assembly", "id"))

    patch "/api/v1/administratio/general_assemblies/#{assembly.id}", headers: @auth, as: :json, params: { notes: "Ordre du jour" }
    assert_response :success
    assert_equal "Ordre du jour", assembly.reload.notes

    attach_pdf(assembly, "pv.pdf")
    attach_pdf(assembly, "comptes.pdf")
    doc = assembly.documents.attachments.order(:id).first
    delete "/api/v1/administratio/general_assemblies/#{assembly.id}/documents/#{doc.id}", headers: @auth
    assert_response :success
    assert_equal %w[comptes.pdf], assembly.reload.documents.map { |d| d.filename.to_s }

    patch "/api/v1/administratio/general_assemblies/#{assembly.id}", headers: @auth, as: :json,
          params: { structure_id: structures(:catalunya_default).id }
    assert_response :unprocessable_content

    assert_difference -> { @hub.general_assemblies.count }, -1 do
      delete "/api/v1/administratio/general_assemblies/#{assembly.id}", headers: @auth
    end
    assert_response :no_content
  end

  # La règle d'interface : l'AG se crée dans la structure choisie dans le
  # sélecteur, pas dans celle par défaut. Un hub à deux structures.
  test "general assemblies: created in the second structure of the hub when it is chosen" do
    second = structures(:yggdrasil)
    post "/api/v1/administratio/general_assemblies", headers: @auth, as: :json,
         params: { held_on: "2026-09-12", title: "AG Yggdrasil", structure_id: second.id }
    assert_response :created
    assert_equal second.id, JSON.parse(response.body).dig("assembly", "structure_id")
    assembly = @hub.general_assemblies.find(JSON.parse(response.body).dig("assembly", "id"))
    assert_equal second, assembly.structure
    assert_not_equal structures(:semisto_asbl), assembly.structure

    get "/api/v1/my/administration/assemblies", headers: @auth
    assert_response :success
    row = JSON.parse(response.body).dig("administration_assemblies", "rows").find { |l| l["id"] == assembly.id }
    assert_equal second.id, row.dig("structure", "id")
  end

  # ── Demandes « devenir effectif » ────────────────────────────────────────────

  test "accept a pending effectif request at the GA date; a decided request is no longer found" do
    enrollment = member_enrollments(:two_wallonie)
    request = FullMemberRequest.create!(hub: @hub, member_enrollment: enrollment, status: "pending", motivation: "Je m'engage")

    patch "/api/v1/administratio/full-member-requests/#{request.id}/accept", headers: @auth, as: :json,
          params: { effective_on: "2026-06-15" }
    assert_response :success
    assert_equal "accepted", request.reload.status
    assert_equal "effectif", enrollment.reload.membership_type
    assert_equal Date.new(2026, 6, 15), request.decided_on

    patch "/api/v1/administratio/full-member-requests/#{request.id}/decline", headers: @auth
    assert_response :not_found
    assert_equal "accepted", request.reload.status
  end

  test "decline a pending effectif request" do
    request = FullMemberRequest.create!(hub: @hub, member_enrollment: member_enrollments(:two_wallonie), status: "pending")
    patch "/api/v1/administratio/full-member-requests/#{request.id}/decline", headers: @auth
    assert_response :success
    assert_equal "declined", request.reload.status
  end

  # ── Comptoir ─────────────────────────────────────────────────────────────────

  test "products: list, create, update, delete; another hub's product is not found" do
    post "/api/v1/administratio/products", headers: @auth, as: :json,
         params: { name: "Pommier", price_cents: 4_000, vat_rate: "6", stock_quantity: 10 }
    assert_response :created
    product = @hub.shop_products.find(JSON.parse(response.body).dig("product", "id"))

    get "/api/v1/administratio/products", headers: @auth
    assert_includes JSON.parse(response.body)["products"].map { |p| p["id"] }, product.id

    patch "/api/v1/administratio/products/#{product.id}", headers: @auth, as: :json, params: { price_euros: "42" }
    assert_response :success
    assert_equal 4_200, product.reload.price_cents

    foreign = @other_hub.shop_products.create!(name: "Ailleurs", price_cents: 100, vat_rate: @other_hub.default_vat_rate)
    delete "/api/v1/administratio/products/#{foreign.id}", headers: @auth
    assert_response :not_found

    delete "/api/v1/administratio/products/#{product.id}", headers: @auth
    assert_response :no_content
  end

  test "sales: a cash sale generates its revenue and stock movement; another hub's product is refused" do
    product = @hub.shop_products.create!(name: "Pommier", price_euros: "40", vat_rate: "6", stock_quantity: 10)

    assert_difference -> { @hub.shop_sales.count }, 1 do
      post "/api/v1/administratio/sales", headers: @auth, as: :json, params: {
        sold_at: Date.current.to_s, payment_method: "cash",
        items_attributes: [ { shop_product_id: product.id, quantity: 2 } ]
      }
    end
    assert_response :created
    sale = @hub.shop_sales.order(:id).last
    assert_equal 8_000, sale.total_cents
    assert_equal 1, sale.revenues.count
    assert_equal 8, product.reload.stock_quantity

    get "/api/v1/administratio/sales", headers: @auth
    assert_includes JSON.parse(response.body)["sales"].map { |s| s["id"] }, sale.id

    foreign = @other_hub.shop_products.create!(name: "Ailleurs", price_cents: 100, vat_rate: @other_hub.default_vat_rate, stock_quantity: 5)
    assert_no_difference -> { Shop::Sale.count } do
      post "/api/v1/administratio/sales", headers: @auth, as: :json, params: {
        sold_at: Date.current.to_s, payment_method: "cash",
        items_attributes: [ { shop_product_id: foreign.id, quantity: 1 } ]
      }
    end
    assert_response :unprocessable_content
    assert_equal 5, foreign.reload.stock_quantity

    contact = @hub.contacts.create!(kind: "person", first_name: "Anne", last_name: "Lambert")
    patch "/api/v1/administratio/sales/#{sale.id}", headers: @auth, as: :json, params: {
      contact_id: contact.id,
      items_attributes: [ { id: sale.items.first.id, quantity: 3, unit_price_cents: 3_500, vat_rate: "21" } ]
    }
    assert_response :success
    body = JSON.parse(response.body)["sale"]
    assert_equal 10_500, body["total_cents"]
    assert_equal contact.id, body["contact_id"]
    assert_equal 7, product.reload.stock_quantity
    revenue = Revenue.find(body["revenue_ids"].sole)
    assert_equal [ "21", 10_500, contact.id ], [ revenue.vat_rate, revenue.total_incl_vat_cents, revenue.contact_id ]

    get "/api/v1/administratio/sales/#{sale.id}", headers: @auth
    assert_equal 3, JSON.parse(response.body)["sale"]["items"].sole["quantity"]

    foreign_contact = @other_hub.contacts.create!(kind: "person", first_name: "Pere", last_name: "Ailleurs")
    patch "/api/v1/administratio/sales/#{sale.id}", headers: @auth, as: :json, params: { contact_id: foreign_contact.id }
    assert_response :unprocessable_content

    assert_difference -> { @hub.shop_sales.count }, -1 do
      delete "/api/v1/administratio/sales/#{sale.id}", headers: @auth
    end
    assert_response :no_content
  end

  # ── Finances : dépense prévue ────────────────────────────────────────────────

  test "a financio bearer reports a planned expense and withdraws it; someone else's is not found" do
    grant!(@member, :financio, hub: @hub)
    auth = bearer(@member, %w[financio])

    assert_difference -> { @hub.expenses.where(status: "planned").count }, 1 do
      post "/api/v1/financio/planned_expenses", headers: auth, as: :json,
           params: { name: "Brochure", amount_excl_vat_euros: "900", payment_date: (Date.current + 20).to_s,
                     structure_id: structures(:semisto_asbl).id }
    end
    assert_response :created
    expense = @hub.expenses.find_by!(name: "Brochure")
    assert_equal @member, expense.requested_by
    assert_equal "0", expense.vat_rate
    assert_equal 90_000, expense.total_incl_vat_cents

    someone_else = Expense.build_planned(hub: @hub, requested_by: @admin, attributes: { name: "Stand", amount_excl_vat_euros: "300" })
    someone_else.save!
    delete "/api/v1/financio/planned_expenses/#{someone_else.id}", headers: auth
    assert_response :not_found
    assert Expense.exists?(someone_else.id)

    assert_difference -> { @hub.expenses.count }, -1 do
      delete "/api/v1/financio/planned_expenses/#{expense.id}", headers: auth
    end
    assert_response :no_content
  end

  test "planned expenses refuse a token without the financio scope" do
    post "/api/v1/financio/planned_expenses", headers: @auth, as: :json, params: { name: "X", amount_excl_vat_euros: "1" }
    assert_response :forbidden
    assert_equal "insufficient_scope", error_code
  end

  # ── Adminland : fusion de personnes ──────────────────────────────────────────

  test "a hub admin merges two mono-hub accounts (dry_run first); a member is refused" do
    survivor = User.create!(email_address: "gagnant@example.com", password: "password", full_name: "Michael G.")
    absorbed = User.create!(email_address: "perdant@example.com", password: "password", full_name: "Michael P.")
    Membership.create!(user: survivor, hub: @hub, role: "member")
    Membership.create!(user: absorbed, hub: @hub, role: "member")
    admin_auth = bearer(@admin, %w[projecto])

    post "/api/v1/adminland/people_merges", headers: bearer(@member, %w[projecto]), as: :json,
         params: { survivor_id: survivor.id, absorbed_id: absorbed.id }
    assert_response :forbidden
    assert User.exists?(absorbed.id)

    post "/api/v1/adminland/people_merges", headers: admin_auth, as: :json,
         params: { survivor_id: survivor.id, absorbed_id: absorbed.id, dry_run: true }
    assert_response :success
    assert JSON.parse(response.body).key?("preview")
    assert User.exists?(absorbed.id), "dry_run ne touche à rien"

    post "/api/v1/adminland/people_merges", headers: admin_auth, as: :json,
         params: { survivor_id: survivor.id, absorbed_id: absorbed.id }
    assert_response :success
    assert_not User.exists?(absorbed.id)
    assert survivor.email_aliases.exists?(email_address: "perdant@example.com")
  end

  test "a multi-hub account needs a superadmin" do
    survivor = User.create!(email_address: "gagnant2@example.com", password: "password", full_name: "A B")
    absorbed = User.create!(email_address: "perdant2@example.com", password: "password", full_name: "A C")
    Membership.create!(user: survivor, hub: @hub, role: "member")
    Membership.create!(user: absorbed, hub: @hub, role: "member")
    Membership.create!(user: absorbed, hub: @other_hub, role: "member")

    post "/api/v1/adminland/people_merges", headers: bearer(@admin, %w[projecto]), as: :json,
         params: { survivor_id: survivor.id, absorbed_id: absorbed.id }
    assert_response :forbidden
    assert_equal "needs_superadmin", error_code
    assert User.exists?(absorbed.id)
  end

  # ── OpenAPI ──────────────────────────────────────────────────────────────────

  test "every new route is published in the OpenAPI spec, without erasing the verbs already there" do
    spec = OpenapiGenerator.call["paths"]
    assert_equal %w[delete get patch], spec["/administratio/expenses/{id}"].keys.sort
    assert_equal %w[delete get patch], spec["/administratio/mileage_claims/{id}"].keys.sort
    %w[
      /administratio/mileage_claims/{id}/approve /administratio/mileage_claims/{id}/mark_paid
      /administratio/members/fee_campaign /administratio/members/conversion_invitations
      /administratio/transactions/{id}/reconcile_km /administratio/sales /financio/planned_expenses
      /adminland/people_merges
    ].each { |path| assert spec.key?(path), "#{path} absent de l'OpenAPI" }
  end

  private

  def bearer(user, scopes)
    token = ApiToken.create!(user: user, hub: @hub, name: "parite-#{SecureRandom.hex(3)}", scopes: scopes)
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  def error_code = JSON.parse(response.body).dig("error", "code")

  def attach_pdf(record, filename)
    record.documents.attach(io: StringIO.new("%PDF-1.4 #{filename}"), filename: filename, content_type: "application/pdf")
  end

  def pending_fee(enrollment, hub)
    enrollment.membership_fees.create!(hub: hub, starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 12, 31),
                                       amount_cents: 2_000, source: "paid_online", status: "pending")
  end

  # Le banc ne livre jamais : delivery_method :test, et rien n'a quitté la file.
  def assert_no_real_email!
    assert_equal :test, ActionMailer::Base.delivery_method
    assert_empty ActionMailer::Base.deliveries, "aucun e-mail livré — seulement mis en file"
  end
end
