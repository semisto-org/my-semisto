require "test_helper"

# #405 — structures juridiques, phase 2 : la vie associative (AG, adhésions, barème,
# cotisations, frais km) et la caisse sont portées PAR une structure.
class StructurePhase2Test < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @default = structures(:semisto_asbl)
    @yggdrasil = structures(:yggdrasil)
    @user = users(:one)
  end

  # ── Défaut automatique (patron de phase 1) ───────────────────────────────
  test "chaque modèle de la vie associative reçoit la structure par défaut sans qu'on la pose" do
    assert_equal @default, @hub.general_assemblies.create!(held_on: Date.current).structure
    assert_equal @default, @hub.membership_fee_rates.create!(membership_type: "adherent", amount_cents: 2_000, valid_from: Date.current).structure
    assert_equal @default, @hub.mileage_claims.create!(user: @user, kilometers: 10, period: "01/2026").structure
  end

  test "la structure explicite l'emporte sur le défaut" do
    ga = @hub.general_assemblies.create!(held_on: Date.current, structure: @yggdrasil)
    assert_equal @yggdrasil, ga.structure
  end

  # Isolation ISC-204 : pas de structure d'un autre hub.
  test "une structure d'un autre hub est refusée" do
    foreign = structures(:catalunya_default)
    ga = @hub.general_assemblies.new(held_on: Date.current, structure: foreign)
    assert_not ga.valid?
    assert_includes ga.errors.attribute_names, :structure
  end

  # ── Une caisse PAR structure ─────────────────────────────────────────────
  test "chaque structure a sa propre caisse, distincte et créée à la demande" do
    default_cash_register = CashAccount.cash_register_for(@hub)
    ygg_cash_register = CashAccount.cash_register_for(@hub, structure: @yggdrasil)

    assert_not_equal default_cash_register.id, ygg_cash_register.id
    assert_equal @default, default_cash_register.structure
    assert_equal @yggdrasil, ygg_cash_register.structure
    # Idempotent : re-demander la caisse ne la recrée pas.
    assert_equal ygg_cash_register.id, CashAccount.cash_register_for(@hub, structure: @yggdrasil).id
    # `structure:` omis = structure par défaut (compat des appels de phase 1).
    assert_equal default_cash_register.id, CashAccount.cash_register_for(@hub).id
  end

  test "deux caisses pour la même structure sont refusées" do
    CashAccount.cash_register_for(@hub, structure: @yggdrasil)
    duplicate = @hub.cash_accounts.new(name: "Caisse bis", kind: "cash", structure: @yggdrasil)
    assert_not duplicate.valid?
  end

  # ── Les mouvements espèces vont à la caisse de LA structure de la pièce ──
  test "une dépense en espèces débite la caisse de sa structure" do
    expense = @hub.expenses.create!(name: "Achat marché", amount_excl_vat_euros: "50", vat_rate: "0",
                                    status: "paid", payment_type: "cash", invoice_date: Date.current,
                                    expense_type: "merchandise", structure: @yggdrasil)
    tx = expense.reload.cash_transaction
    assert_not_nil tx
    assert_equal @yggdrasil, tx.cash_account.structure
    assert_equal(-5_000, tx.amount_cents)
    # La caisse de la structure par défaut n'a pas bougé.
    assert_equal 0, CashAccount.cash_register_for(@hub, structure: @default).balance_cents
    assert_equal(-5_000, CashAccount.cash_register_for(@hub, structure: @yggdrasil).balance_cents)
  end

  test "une recette en espèces crédite la caisse de sa structure" do
    revenue = @hub.revenues.create!(name: "Vente plants", amount_excl_vat_euros: "30", vat_rate: "0",
                                    status: "received", payment_method: "cash", date: Date.current,
                                    structure: @yggdrasil)
    assert_equal @yggdrasil, revenue.reload.cash_transaction.cash_account.structure
    assert_equal 3_000, CashAccount.cash_register_for(@hub, structure: @yggdrasil).balance_cents
  end

  # ── Frais km → dépense de remboursement ──────────────────────────────────
  test "une note de frais payée génère sa dépense dans LA structure de la note" do
    claim = @hub.mileage_claims.create!(user: @user, kilometers: 100, period: "01/2026", structure: @yggdrasil)
    claim.update!(status: "approved")
    claim.mark_paid!(on: Date.current)

    expense = claim.reload.expense
    assert_not_nil expense
    assert_equal @yggdrasil, expense.structure, "la dépense de remboursement suit la structure de la note"
    assert_equal claim.amount_cents, expense.total_incl_vat_cents
  end

  # ── Barème et cotisations par structure ──────────────────────────────────
  test "le barème est cherché dans la structure demandée" do
    @hub.membership_fee_rates.create!(membership_type: "adherent", amount_cents: 2_000,
                                      valid_from: Date.current - 1.day, structure: @default)
    @hub.membership_fee_rates.create!(membership_type: "adherent", amount_cents: 5_000,
                                      valid_from: Date.current - 1.day, structure: @yggdrasil)

    assert_equal 2_000, MembershipFeeRate.amount_for(hub: @hub, membership_type: "adherent")
    assert_equal 2_000, MembershipFeeRate.amount_for(hub: @hub, membership_type: "adherent", structure: @default)
    assert_equal 5_000, MembershipFeeRate.amount_for(hub: @hub, membership_type: "adherent", structure: @yggdrasil)
  end

  test "une cotisation hérite de la structure de son adhésion, pas du défaut du hub" do
    enrollment = member_enrollments(:one_wallonie)
    enrollment.update!(structure: @yggdrasil)
    fee = enrollment.membership_fees.create!(hub: @hub, starts_on: Date.current, ends_on: Date.current + 1.year,
                                             amount_cents: 5_000, source: "paid_manual", status: "pending")
    assert_equal @yggdrasil, fee.structure
  end

  # Le renouvellement ne mélange pas les structures : montant ET cotisation de
  # l'ASBL à laquelle le membre adhère.
  test "le renouvellement émet la cotisation dans la structure de l'adhésion" do
    enrollment = member_enrollments(:one_wallonie)
    enrollment.update!(structure: @yggdrasil, membership_type: "adherent")
    enrollment.membership_fees.create!(hub: @hub, structure: @yggdrasil, starts_on: Date.current - 1.year,
                                       ends_on: Date.current + 1.week, amount_cents: 5_000,
                                       source: "paid_manual", status: "paid", paid_at: Time.current)
    # Deux barèmes concurrents : seul celui de la structure de l'adhésion s'applique.
    @hub.membership_fee_rates.create!(membership_type: "adherent", amount_cents: 2_000, valid_from: Date.current - 1.year, structure: @default)
    @hub.membership_fee_rates.create!(membership_type: "adherent", amount_cents: 7_000, valid_from: Date.current - 1.year, structure: @yggdrasil)

    assert_difference -> { enrollment.membership_fees.count }, 1 do
      MembershipRenewalsJob.new.perform
    end
    fee = enrollment.membership_fees.order(:id).last
    assert_equal @yggdrasil, fee.structure
    assert_equal 7_000, fee.amount_cents, "le montant vient du barème de LA structure"
  end

  # ── Provisioning d'un hub neuf ───────────────────────────────────────────
  test "un hub fraîchement provisionné reçoit sa structure par défaut" do
    hub, = Hub.provision!(name: "Hub Test #405", admin_email: "admin405@example.com")
    assert_not_nil Structure.default_for(hub)
    assert_equal hub.name, Structure.default_for(hub).name
    # …et l'adhésion créée au passage est bien rattachée à cette structure.
    assert_equal Structure.default_for(hub), hub.member_enrollments.first&.structure
  end
end
