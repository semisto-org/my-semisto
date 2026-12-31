require "test_helper"

# Les Semos nés des factures (epic #826 phase 5, D1, D21, D25, ISC-1604) : la
# part des recettes encaissées au pot commun, et la part offerte aux client·es
# des projets de design. Comme pour les heures, ce qui est éprouvé avant tout :
# une recette ne crée jamais deux fois sa part, et une correction de la compta
# se lit dans le registre au lieu de le réécrire.
class SemosInvoiceSharesTest < ActiveSupport::TestCase
  OPENED_ON = Date.new(2026, 10, 1)
  PAID_ON = Date.new(2026, 10, 14)

  setup do
    travel_to Time.zone.local(2026, 10, 16, 3, 10)
    @hub = hubs(:wallonie)
    @hub.ensure_default_structure!
    @user = users(:one)
    @structure = Structure.default_for(@hub) || @hub.structures.create!(name: "Semisto ASBL", default: true)
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: OPENED_ON))
    SemosAccount.ensure_for!(@hub)
    @pot = SemosAccount.system!(@hub, :community_pot)
    @design = Project.create!(hub: @hub, name: "Les Griants", kind: "design", creator: @user, access: "all_access")
    @client = @hub.contacts.create!(kind: "person", first_name: "Claire", last_name: "Desmet", email: "claire@example.org")
    ProjectHolder.create!(project: @design, contact: @client, primary: true)
  end

  teardown { travel_back }

  def revenue(amount: 600_000, status: "received", paid_on: PAID_ON, project: nil, **attrs)
    Revenue.create!(hub: @hub, structure: @structure, name: attrs.delete(:name) || "Facture d'acompte",
                    date: paid_on, received_at: (paid_on if status == "received"), status: status,
                    payment_method: "bank_transfer", vat_rate: "21", amount_excl_vat_cents: amount,
                    project: project, **attrs)
  end

  def run! = Semos::InvoiceShares.run!(on: Date.current)

  def fees = SemosEntry.where(kind: "invoice_fee")
  def shares = SemosEntry.where(kind: "client_share")

  def client_wallet
    Semos::Wallet.activate!(@client.reload.member, accepted_version: SemosCharter::VERSION)
  end

  # ── La part des factures, au pot commun ──────────────────────────────────

  test "une recette encaissée verse 5 % de son HT au pot commun, au taux de 40 € le Semos" do
    revenue = self.revenue(name: "Jardin de l'école")
    result = run!

    assert_equal 1, result.granted
    assert_equal 750, @pot.balance_cents # 6 000 € × 5 % = 300 € = 7,5 Semos
    fee = fees.sole
    assert_equal revenue, fee.source
    assert_equal "Facture « Jardin de l'école » · 6 000 € HT encaissés le 14 octobre", fee.memo
    assert Semos::Ledger.verify_chain.ok?
  end

  test "la part ne va jamais au pôle qui facture ni à la personne qui a travaillé" do
    pole = @hub.poles.find_by(canonical_key: "design_lab") || @hub.poles.create!(label: "Design Lab", canonical_key: "design_lab")
    revenue(pole: pole)
    run!
    assert_equal [ @pot.id ], fees.pluck(:credit_account_id)
  end

  test "les ventes de la pépinière-école sont des fournitures : 1 %" do
    nursery = @hub.poles.find_by(canonical_key: "nursery") || @hub.poles.create!(label: "Pépinière-école", canonical_key: "nursery")
    revenue(amount: 400_000, pole: nursery)
    run!
    assert_equal 100, @pot.balance_cents # 4 000 € × 1 % = 40 € = 1 Semos
  end

  test "un brouillon, une facture pas encore payée, un encaissement d'avant l'ouverture ou un avoir ne créent rien" do
    revenue(status: "draft")
    revenue(status: "confirmed")
    revenue(paid_on: OPENED_ON - 1)
    revenue(amount: -600_000, preserve_totals: true, total_incl_vat_cents: -726_000)
    assert_equal 0, run!.granted
  end

  test "rejouer la nuit ne crée rien de plus" do
    revenue
    run!
    assert_no_difference -> { SemosEntry.count } do
      assert_equal Semos::InvoiceShares::Result.empty, run!
    end
  end

  test "corriger le montant : contre-passation visible, puis la bonne part" do
    revenue = self.revenue
    run!
    revenue.update!(amount_excl_vat_cents: 800_000)

    result = run!
    assert_equal 1, result.corrected
    assert_equal 1_000, @pot.balance_cents
    assert_match "Part retirée", SemosEntry.find_by(kind: "reversal").memo
    assert_equal Semos::InvoiceShares::Result.empty, run!
  end

  test "sortir une recette d'« Encaissée » ou la supprimer retire la part" do
    unpaid = revenue
    deleted = revenue(name: "Solde")
    run!
    unpaid.update!(status: "confirmed")
    deleted.deletion_reason = "Doublon" # pièce numérotée (audit 2026-10-20)
    deleted.destroy!

    assert_equal 2, run!.withdrawn
    assert_equal 0, @pot.balance_cents
    assert Semos::Ledger.verify_chain.ok?
  end

  test "la règle du jour de l'encaissement fait foi : un nouveau taux ne recalcule pas le passé" do
    revenue
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 10, 15), invoice_fee_rate_bp: 1_000))
    revenue(paid_on: Date.new(2026, 10, 15), name: "Solde")
    run!
    assert_equal [ 750, 1_500 ], fees.order(:sequence).pluck(:amount_cents)
    assert_equal Semos::InvoiceShares::Result.empty, run!
  end

  # ── La part client, sur les projets de design ────────────────────────────

  test "le client d'un projet de design reçoit 5 % de ce qu'il paie, en Semos" do
    revenue(project: @design)
    wallet = client_wallet
    result = run!

    assert_equal 2, result.granted # la part au pot, la part client
    assert_equal 500 + 750, wallet.balance_cents
    share = shares.sole
    assert_equal "Les Griants · ta facture de 6 000 € HT payée le 14 octobre", share.memo
    assert_equal 750, @pot.balance_cents, "la part client s'ajoute à celle du pot, elle ne la remplace pas"
  end

  test "acompte puis solde : chaque facture payée donne sa part" do
    revenue(project: @design, amount: 200_000)
    wallet = client_wallet
    run!
    revenue(project: @design, amount: 400_000, name: "Solde")
    run!
    assert_equal 500 + 750, wallet.balance_cents
  end

  test "sans portefeuille, la part attend ; elle arrive la nuit qui suit l'activation" do
    revenue(project: @design)
    run!
    assert_equal 0, shares.count

    wallet = client_wallet
    assert_equal 750, Semos::InvoiceShares.pending_for(wallet)
    assert_equal 1, run!.granted
    assert_equal 0, Semos::InvoiceShares.pending_for(wallet)
  end

  test "deux porteurs se partagent la part" do
    other = @hub.contacts.create!(kind: "person", first_name: "Paul", last_name: "Desmet", email: "paul@example.org")
    ProjectHolder.create!(project: @design, contact: other)
    revenue(project: @design)
    light = client_wallet
    paul = Semos::Wallet.activate!(other.reload.member, accepted_version: SemosCharter::VERSION)
    run!
    assert_equal [ 875, 875 ], [ light.balance_cents, paul.balance_cents ] # 5 + 3,75 chacun
  end

  test "une recette d'un autre projet que le chantier de design ne donne pas de part client" do
    circle = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user)
    revenue(project: @design, status: "confirmed") # l'adhésion offerte, pour pouvoir activer
    wallet = client_wallet
    revenue(project: circle)
    run!
    assert_equal 0, shares.count
    assert_equal 500, wallet.balance_cents
  end

  test "un porteur retiré du projet perd la part, contre-passée" do
    revenue(project: @design)
    wallet = client_wallet
    run!
    ProjectHolder.where(project: @design).destroy_all

    assert_equal 1, run!.withdrawn
    assert_equal 500, wallet.balance_cents
  end

  test "le job tourne chaque nuit" do
    config = YAML.safe_load_file(Rails.root.join("config/recurring.yml"), aliases: true)
    %w[production development].each do |env|
      assert_equal "SemosInvoicesJob", config.dig(env, "semos_invoices", "class")
    end
    revenue
    assert_equal 1, SemosInvoicesJob.perform_now.granted
  end
end
